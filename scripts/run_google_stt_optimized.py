import csv
import os
import shutil
import subprocess
import traceback
from pathlib import Path

import imageio_ffmpeg
from google.cloud import speech

from stt_eval_utils import evaluate_rows


PROJECT_ROOT = Path(__file__).resolve().parents[1]
INPUT_PATH = PROJECT_ROOT / "data" / "final_pairs.csv"
OLD_RESULTS_PATH = PROJECT_ROOT / "data" / "stt_results_google.csv"
OUTPUT_PATH = PROJECT_ROOT / "data" / "stt_results_google_optimized.csv"
OPTIMIZED_ROOT = PROJECT_ROOT / "results" / "optimized_audio"
MODEL_NAME = "google-stt"

OUTPUT_COLUMNS = [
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


def read_csv(path):
    with path.open("r", encoding="utf-8-sig", newline="") as file:
        return list(csv.DictReader(file))


def configure_ffmpeg():
    ffmpeg_exe = Path(imageio_ffmpeg.get_ffmpeg_exe())
    tools_dir = PROJECT_ROOT / "tools"
    tools_dir.mkdir(exist_ok=True)
    project_ffmpeg = tools_dir / "ffmpeg.exe"

    if not project_ffmpeg.exists():
        shutil.copyfile(ffmpeg_exe, project_ffmpeg)

    os.environ["PATH"] = f"{tools_dir}{os.pathsep}{ffmpeg_exe.parent}{os.pathsep}{os.environ.get('PATH', '')}"
    return project_ffmpeg


def optimize_audio(ffmpeg_exe, source_path):
    relative = source_path.relative_to(PROJECT_ROOT)
    target_path = OPTIMIZED_ROOT / relative
    target_path.parent.mkdir(parents=True, exist_ok=True)

    command = [
        str(ffmpeg_exe),
        "-y",
        "-hide_banner",
        "-loglevel",
        "error",
        "-i",
        str(source_path),
        "-af",
        "afftdn",
        "-ar",
        "16000",
        "-ac",
        "1",
        str(target_path),
    ]
    subprocess.run(command, check=True)
    return target_path


def transcribe_audio(client, audio_path):
    content = audio_path.read_bytes()
    audio = speech.RecognitionAudio(content=content)
    config = speech.RecognitionConfig(
        encoding=speech.RecognitionConfig.AudioEncoding.LINEAR16,
        sample_rate_hertz=16000,
        language_code="tr-TR",
        audio_channel_count=1,
        enable_automatic_punctuation=True,
    )
    response = client.recognize(config=config, audio=audio)
    return " ".join(
        result.alternatives[0].transcript.strip()
        for result in response.results
        if result.alternatives
    ).strip()


def build_row(pair, audio_type, audio_path, expected_text, stt_text):
    return {
        "pair_id": pair.get("pair_id", ""),
        "recorder": pair.get("recorder", ""),
        "person_id": pair.get("person_id", ""),
        "order": pair.get("order", ""),
        "audio_type": audio_type,
        "audio_path": audio_path,
        "correct_text": pair.get("correct_text", ""),
        "expected_text": expected_text,
        "error_text": pair.get("error_text", "") if audio_type == "y" else "",
        "error_labels": pair.get("error_labels", "") if audio_type == "y" else "",
        "model_name": MODEL_NAME,
        "stt_text": stt_text,
    }


def print_metrics(title, metrics):
    print(title)
    print(f"  Satir: {metrics['rows']}")
    print(f"  WER: {metrics['wer']:.6f}")
    print(f"  CER: {metrics['cer']:.6f}")
    print(f"  Exact Match (%): {metrics['exact_match_percent']:.2f}")
    print(f"  Exact Match (adet): {metrics['exact_match_count']}")


def main():
    pairs = read_csv(INPUT_PATH)
    ffmpeg_exe = configure_ffmpeg()
    client = speech.SpeechClient()

    rows = []
    error_details = []

    for pair in pairs:
        audio_items = (
            ("d", pair.get("correct_audio", ""), pair.get("correct_text", "")),
            ("y", pair.get("error_audio", ""), pair.get("error_text", "")),
        )

        for audio_type, relative_audio_path, expected_text in audio_items:
            source_path = PROJECT_ROOT / relative_audio_path
            if not source_path.exists():
                message = f"Dosya bulunamadi: {relative_audio_path}"
                error_details.append(message)
                print(f"Uyari: {message}")
                continue

            try:
                optimized_path = optimize_audio(ffmpeg_exe, source_path)
                stt_text = transcribe_audio(client, optimized_path)
            except subprocess.CalledProcessError as error:
                message = f"ffmpeg hatasi: {relative_audio_path}: {error}"
                error_details.append(message)
                print(f"Hata: {message}")
                continue
            except Exception as error:
                message = f"Google STT hatasi: {relative_audio_path}: {type(error).__name__}: {error}"
                error_details.append(message)
                print(f"Hata: {message}")
                if len(error_details) <= 5:
                    print(traceback.format_exc().rstrip())
                continue

            rows.append(build_row(pair, audio_type, relative_audio_path, expected_text, stt_text))

    with OUTPUT_PATH.open("w", encoding="utf-8", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=OUTPUT_COLUMNS)
        writer.writeheader()
        writer.writerows(rows)

    optimized_metrics = evaluate_rows(rows)
    print_metrics("Google STT optimized", optimized_metrics)

    if OLD_RESULTS_PATH.exists():
        old_rows = read_csv(OLD_RESULTS_PATH)
        old_metrics = evaluate_rows(old_rows)
        print_metrics("Google STT once", old_metrics)
        print("Karsilastirma")
        print(f"  WER once/sonra: {old_metrics['wer']:.6f} -> {optimized_metrics['wer']:.6f}")
        print(f"  CER once/sonra: {old_metrics['cer']:.6f} -> {optimized_metrics['cer']:.6f}")
        print(
            "  Exact Match once/sonra: "
            f"{old_metrics['exact_match_percent']:.2f}% ({old_metrics['exact_match_count']}) -> "
            f"{optimized_metrics['exact_match_percent']:.2f}% ({optimized_metrics['exact_match_count']})"
        )

    print(f"Toplam satir sayisi: {len(rows)}")
    print(f"Hata sayisi: {len(error_details)}")
    if error_details:
        print("Ilk hata detaylari:")
        for detail in error_details[:10]:
            print(f"- {detail}")
    print(f"Cikti CSV yolu: {OUTPUT_PATH}")


if __name__ == "__main__":
    main()
