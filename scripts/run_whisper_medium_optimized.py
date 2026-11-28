import csv
import os
import re
import wave
from pathlib import Path

import numpy as np


MODEL_NAME = "medium"
MODEL_LABEL = "whisper-medium"
PAIRS_FILE = Path("data") / "final_pairs.csv"
BASELINE_FILE = Path("data") / "stt_results_medium.csv"
OUTPUT_FILE = Path("data") / "stt_results_medium_optimized.csv"
SAMPLE_RATE = 16000

FIELDNAMES = [
    "pair_id",
    "recorder",
    "person_id",
    "order",
    "audio_type",
    "audio_path",
    "correct_text",
    "expected_text",
    "error_text",
    "error_labels",
    "model_name",
    "stt_text",
]


try:
    import whisper
except ImportError as exc:
    raise SystemExit(
        "whisper paketi bulunamadi. Kurmak icin: pip install openai-whisper"
    ) from exc


def normalize_text(text):
    text = (text or "").casefold()
    text = re.sub(r"[^\w\s]", " ", text, flags=re.UNICODE)
    text = re.sub(r"\s+", " ", text).strip()
    return text


def edit_distance(source, target):
    previous = list(range(len(target) + 1))

    for i, source_item in enumerate(source, start=1):
        current = [i]

        for j, target_item in enumerate(target, start=1):
            insert_cost = current[j - 1] + 1
            delete_cost = previous[j] + 1
            replace_cost = previous[j - 1] + (source_item != target_item)
            current.append(min(insert_cost, delete_cost, replace_cost))

        previous = current

    return previous[-1]


def read_csv(path):
    with path.open("r", newline="", encoding="utf-8-sig") as csv_file:
        return list(csv.DictReader(csv_file))


def build_audio_tasks(pair_row):
    return [
        ("d", pair_row["correct_audio"]),
        ("y", pair_row["error_audio"]),
    ]


def load_wav_audio(audio_file):
    with wave.open(str(audio_file), "rb") as wav_file:
        channels = wav_file.getnchannels()
        sample_width = wav_file.getsampwidth()
        sample_rate = wav_file.getframerate()
        frames = wav_file.readframes(wav_file.getnframes())

    if sample_rate != SAMPLE_RATE:
        raise ValueError(f"Beklenen sample rate {SAMPLE_RATE}, bulunan: {sample_rate}")

    if sample_width == 2:
        audio = np.frombuffer(frames, dtype=np.int16).astype(np.float32) / 32768.0
    elif sample_width == 4:
        audio = np.frombuffer(frames, dtype=np.int32).astype(np.float32) / 2147483648.0
    else:
        raise ValueError(f"Desteklenmeyen WAV bit derinligi: {sample_width * 8}")

    if channels > 1:
        audio = audio.reshape(-1, channels).mean(axis=1)

    return audio


def denoise_audio(audio, frame_size=1024, hop_size=256):
    if len(audio) < frame_size:
        return audio.copy()

    original_length = len(audio)
    window = np.hanning(frame_size).astype(np.float32)
    frame_count = int(np.ceil((original_length - frame_size) / hop_size)) + 1
    padded_length = (frame_count - 1) * hop_size + frame_size
    padded = np.zeros(padded_length, dtype=np.float32)
    padded[:original_length] = audio

    spectra = []
    phases = []
    for start in range(0, padded_length - frame_size + 1, hop_size):
        frame = padded[start : start + frame_size] * window
        spectrum = np.fft.rfft(frame)
        spectra.append(np.abs(spectrum))
        phases.append(np.angle(spectrum))

    magnitudes = np.stack(spectra)
    phases = np.stack(phases)

    noise_floor = np.percentile(magnitudes, 15, axis=0)
    threshold = noise_floor * 1.25
    gain = np.clip((magnitudes - threshold) / (magnitudes + 1e-8), 0.25, 1.0)
    cleaned_magnitudes = magnitudes * gain

    output = np.zeros(padded_length, dtype=np.float32)
    window_sum = np.zeros(padded_length, dtype=np.float32)

    for index, start in enumerate(range(0, padded_length - frame_size + 1, hop_size)):
        spectrum = cleaned_magnitudes[index] * np.exp(1j * phases[index])
        frame = np.fft.irfft(spectrum, n=frame_size).astype(np.float32)
        output[start : start + frame_size] += frame * window
        window_sum[start : start + frame_size] += window * window

    nonzero = window_sum > 1e-8
    output[nonzero] /= window_sum[nonzero]
    output = np.clip(output[:original_length], -1.0, 1.0)

    return output.astype(np.float32)


def summarize_results(rows):
    word_errors = 0
    word_total = 0
    char_errors = 0
    char_total = 0
    exact_match_count = 0

    for row in rows:
        reference = normalize_text(row.get("expected_text", ""))
        prediction = normalize_text(row.get("stt_text", ""))

        reference_words = reference.split()
        prediction_words = prediction.split()

        if reference_words:
            word_errors += edit_distance(reference_words, prediction_words)
            word_total += len(reference_words)
        else:
            word_errors += 0 if not prediction_words else 1
            word_total += 1

        if reference:
            char_errors += edit_distance(reference, prediction)
            char_total += len(reference)
        else:
            char_errors += 0 if not prediction else 1
            char_total += 1

        if reference == prediction:
            exact_match_count += 1

    total = len(rows)
    exact_match_rate = exact_match_count / total if total else 0.0

    return {
        "wer": word_errors / word_total if word_total else 0.0,
        "cer": char_errors / char_total if char_total else 0.0,
        "exact_match_rate": exact_match_rate,
        "exact_match_count": exact_match_count,
        "total": total,
    }


def print_summary(title, summary):
    print(title)
    print(f"WER: {summary['wer']:.6f}")
    print(f"CER: {summary['cer']:.6f}")
    print(f"Exact Match: {summary['exact_match_rate'] * 100:.2f}%")
    print(f"Exact Match adet: {summary['exact_match_count']}")
    print(f"Toplam satir: {summary['total']}")


def main():
    if not PAIRS_FILE.exists():
        raise SystemExit(f"final_pairs.csv bulunamadi: {PAIRS_FILE}")

    pairs = read_csv(PAIRS_FILE)
    append_missing = os.environ.get("WHISPER_APPEND_MISSING") == "1"
    existing_keys = set()

    if append_missing and OUTPUT_FILE.exists():
        for row in read_csv(OUTPUT_FILE):
            existing_keys.add((row["pair_id"], row["audio_type"]))

    total_audio_count = (len(pairs) * 2) - len(existing_keys)
    processed_count = 0
    error_count = 0

    print(f"Model yukleniyor: {MODEL_NAME}")
    model = whisper.load_model(MODEL_NAME)

    OUTPUT_FILE.parent.mkdir(exist_ok=True)

    output_mode = "a" if append_missing else "w"

    with OUTPUT_FILE.open(output_mode, newline="", encoding="utf-8") as csv_file:
        writer = csv.DictWriter(csv_file, fieldnames=FIELDNAMES)

        if not append_missing:
            writer.writeheader()

        for pair_row in pairs:
            for audio_type, audio_path in build_audio_tasks(pair_row):
                if (pair_row["pair_id"], audio_type) in existing_keys:
                    continue

                audio_file = Path(audio_path)

                if not audio_file.exists():
                    print(f"Dosya yok, atlandi: {audio_path}")
                    error_count += 1
                    continue

                try:
                    print(
                        f"[{processed_count + 1}/{total_audio_count}] "
                        f"Isleniyor: {audio_path}"
                    )
                    audio = load_wav_audio(audio_file)
                    optimized_audio = denoise_audio(audio)
                    result = model.transcribe(
                        optimized_audio,
                        language="tr",
                        temperature=0,
                        beam_size=5,
                        fp16=False,
                    )
                    stt_text = result["text"].strip()
                except Exception as exc:
                    print(f"Hata, atlandi: {audio_path} -> {exc}")
                    error_count += 1
                    continue

                correct_text = pair_row["correct_text"]
                error_text = pair_row.get("error_text", "")
                error_labels = pair_row.get("error_labels", "")
                expected_text = correct_text if audio_type == "d" else error_text

                writer.writerow(
                    {
                        "pair_id": pair_row["pair_id"],
                        "recorder": pair_row["recorder"],
                        "person_id": pair_row["person_id"],
                        "order": pair_row["order"],
                        "audio_type": audio_type,
                        "audio_path": audio_path,
                        "correct_text": correct_text,
                        "expected_text": expected_text,
                        "error_text": "" if audio_type == "d" else error_text,
                        "error_labels": "" if audio_type == "d" else error_labels,
                        "model_name": MODEL_LABEL,
                        "stt_text": stt_text,
                    }
                )
                csv_file.flush()
                processed_count += 1

    optimized_rows = read_csv(OUTPUT_FILE)
    optimized_summary = summarize_results(optimized_rows)

    print()
    print_summary("Optimizasyon sonrasi:", optimized_summary)

    if BASELINE_FILE.exists():
        baseline_rows = read_csv(BASELINE_FILE)
        baseline_summary = summarize_results(baseline_rows)

        print()
        print_summary("Optimizasyon oncesi:", baseline_summary)

        print()
        print("Once/Sonra karsilastirma:")
        print(
            "WER: "
            f"{baseline_summary['wer']:.6f} -> {optimized_summary['wer']:.6f}"
        )
        print(
            "CER: "
            f"{baseline_summary['cer']:.6f} -> {optimized_summary['cer']:.6f}"
        )
        print(
            "Exact Match: "
            f"{baseline_summary['exact_match_rate'] * 100:.2f}% "
            f"({baseline_summary['exact_match_count']}) -> "
            f"{optimized_summary['exact_match_rate'] * 100:.2f}% "
            f"({optimized_summary['exact_match_count']})"
        )

    print()
    print(f"Toplam islenen ses sayisi: {processed_count}")
    print(f"Hata veren dosya sayisi: {error_count}")
    print(f"Cikti CSV yolu: {OUTPUT_FILE}")


if __name__ == "__main__":
    main()
