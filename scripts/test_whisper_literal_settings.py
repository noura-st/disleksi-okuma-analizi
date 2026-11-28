"""Compare Whisper Medium decoding settings for more literal transcription."""

import csv
import os
import re
import sys
from pathlib import Path

import whisper

PROJECT_ROOT = Path(__file__).resolve().parents[1]
if str(PROJECT_ROOT) not in sys.path:
    sys.path.insert(0, str(PROJECT_ROOT))

from scripts.run_whisper_medium_optimized import denoise_audio, load_wav_audio


PAIRS_FILE = Path("data") / "final_pairs.csv"
BASELINE_FILE = Path("data") / "stt_results_medium_optimized.csv"
OUTPUT_FILE = Path("data") / "whisper_literal_settings_comparison.csv"
SAMPLE_LIMIT = int(os.environ.get("LITERAL_SAMPLE_LIMIT", "12"))
SAMPLE_MODE = os.environ.get("LITERAL_SAMPLE_MODE", "diverse")

SETTINGS = [
    {
        "setting_name": "beam5_condition_on_denoise_on_current",
        "beam_size": 5,
        "condition_on_previous_text": True,
        "denoise": True,
    },
    {
        "setting_name": "beam1_condition_on_denoise_on",
        "beam_size": 1,
        "condition_on_previous_text": True,
        "denoise": True,
    },
    {
        "setting_name": "beam5_condition_off_denoise_on",
        "beam_size": 5,
        "condition_on_previous_text": False,
        "denoise": True,
    },
    {
        "setting_name": "beam1_condition_off_denoise_on",
        "beam_size": 1,
        "condition_on_previous_text": False,
        "denoise": True,
    },
    {
        "setting_name": "beam5_condition_on_denoise_off",
        "beam_size": 5,
        "condition_on_previous_text": True,
        "denoise": False,
    },
    {
        "setting_name": "beam1_condition_off_denoise_off",
        "beam_size": 1,
        "condition_on_previous_text": False,
        "denoise": False,
    },
]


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


def select_sample_rows(rows, limit, baseline_by_pair=None):
    y_rows = [
        row
        for row in rows
        if row.get("error_audio")
        and row.get("error_text")
        and Path(row["error_audio"]).exists()
    ]

    if SAMPLE_MODE == "corrected" and baseline_by_pair:
        corrected_rows = []
        for row in y_rows:
            stt_text = baseline_by_pair.get(row["pair_id"], "")
            if not stt_text:
                continue

            prediction = normalize_text(stt_text)
            correct = normalize_text(row["correct_text"])
            error = normalize_text(row["error_text"])
            if edit_distance(correct, prediction) < edit_distance(error, prediction):
                corrected_rows.append(row)
            elif prediction == correct and correct != error:
                corrected_rows.append(row)

        if corrected_rows:
            return corrected_rows[:limit]

    selected = []
    seen_recorders = set()
    seen_labels = set()

    for row in y_rows:
        primary_label = row.get("error_labels", "").split(",")[0].strip()
        recorder = row.get("recorder", "")
        if recorder not in seen_recorders or primary_label not in seen_labels:
            selected.append(row)
            seen_recorders.add(recorder)
            seen_labels.add(primary_label)
        if len(selected) >= limit:
            return selected

    for row in y_rows:
        if row not in selected:
            selected.append(row)
        if len(selected) >= limit:
            break

    return selected


def load_baseline_by_pair():
    if not BASELINE_FILE.exists():
        return {}

    baseline = {}
    for row in read_csv(BASELINE_FILE):
        if row.get("audio_type") == "y":
            baseline[row["pair_id"]] = row.get("stt_text", "")
    return baseline


def score_prediction(reference_text, correct_text, stt_text):
    reference = normalize_text(reference_text)
    correct = normalize_text(correct_text)
    prediction = normalize_text(stt_text)

    reference_words = reference.split()
    prediction_words = prediction.split()

    word_errors = edit_distance(reference_words, prediction_words)
    char_errors = edit_distance(reference, prediction)
    correct_char_errors = edit_distance(correct, prediction)
    reference_char_errors = edit_distance(reference, prediction)

    return {
        "wer": word_errors / len(reference_words) if reference_words else 0.0,
        "cer": char_errors / len(reference) if reference else 0.0,
        "exact_match": int(reference == prediction),
        "closer_to_error_text": int(reference_char_errors <= correct_char_errors),
    }


def summarize(rows):
    grouped = {}
    for row in rows:
        grouped.setdefault(row["setting_name"], []).append(row)

    summary = []
    for setting_name, items in grouped.items():
        count = len(items)
        summary.append(
            {
                "setting_name": setting_name,
                "avg_wer": sum(float(item["wer"]) for item in items) / count,
                "avg_cer": sum(float(item["cer"]) for item in items) / count,
                "exact_match_rate": sum(int(item["exact_match"]) for item in items)
                / count,
                "closer_to_error_text_rate": sum(
                    int(item["closer_to_error_text"]) for item in items
                )
                / count,
                "total_audio": count,
            }
        )

    return sorted(
        summary,
        key=lambda item: (
            item["avg_wer"],
            item["avg_cer"],
            -item["exact_match_rate"],
            -item["closer_to_error_text_rate"],
        ),
    )


def transcribe(model, audio, setting):
    transcribe_kwargs = {
        "language": "tr",
        "temperature": 0,
        "beam_size": setting["beam_size"],
        "condition_on_previous_text": setting["condition_on_previous_text"],
        "fp16": False,
    }
    result = model.transcribe(audio, **transcribe_kwargs)
    return result["text"].strip()


def main():
    rows = read_csv(PAIRS_FILE)
    baseline_by_pair = load_baseline_by_pair()
    sample_rows = select_sample_rows(rows, SAMPLE_LIMIT, baseline_by_pair)

    print(f"Test edilecek y ses sayisi: {len(sample_rows)}")
    print(f"Ornek secim modu: {SAMPLE_MODE}")
    print("Model yukleniyor: medium")
    model = whisper.load_model("medium")

    result_rows = []

    for index, pair_row in enumerate(sample_rows, start=1):
        audio_path = pair_row["error_audio"]
        print(f"[{index}/{len(sample_rows)}] {audio_path}")
        raw_audio = load_wav_audio(Path(audio_path))
        denoised_audio = denoise_audio(raw_audio)

        if pair_row["pair_id"] in baseline_by_pair:
            stt_text = baseline_by_pair[pair_row["pair_id"]]
            scores = score_prediction(
                pair_row["error_text"], pair_row["correct_text"], stt_text
            )
            result_rows.append(
                {
                    "pair_id": pair_row["pair_id"],
                    "recorder": pair_row["recorder"],
                    "order": pair_row["order"],
                    "audio_path": audio_path,
                    "correct_text": pair_row["correct_text"],
                    "error_text": pair_row["error_text"],
                    "error_labels": pair_row.get("error_labels", ""),
                    "setting_name": "saved_medium_optimized_baseline",
                    "stt_text": stt_text,
                    **scores,
                }
            )

        for setting in SETTINGS:
            audio = denoised_audio if setting["denoise"] else raw_audio
            stt_text = transcribe(model, audio, setting)
            scores = score_prediction(
                pair_row["error_text"], pair_row["correct_text"], stt_text
            )
            result_rows.append(
                {
                    "pair_id": pair_row["pair_id"],
                    "recorder": pair_row["recorder"],
                    "order": pair_row["order"],
                    "audio_path": audio_path,
                    "correct_text": pair_row["correct_text"],
                    "error_text": pair_row["error_text"],
                    "error_labels": pair_row.get("error_labels", ""),
                    "setting_name": setting["setting_name"],
                    "stt_text": stt_text,
                    **scores,
                }
            )

    OUTPUT_FILE.parent.mkdir(exist_ok=True)
    with OUTPUT_FILE.open("w", newline="", encoding="utf-8") as csv_file:
        fieldnames = [
            "pair_id",
            "recorder",
            "order",
            "audio_path",
            "correct_text",
            "error_text",
            "error_labels",
            "setting_name",
            "stt_text",
            "wer",
            "cer",
            "exact_match",
            "closer_to_error_text",
        ]
        writer = csv.DictWriter(csv_file, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(result_rows)

    print()
    print("Ayar ozeti (error_text referans alindi):")
    for item in summarize(result_rows):
        print(
            f"{item['setting_name']}: "
            f"WER={item['avg_wer']:.6f}, "
            f"CER={item['avg_cer']:.6f}, "
            f"Exact={item['exact_match_rate'] * 100:.2f}%, "
            f"ErrorText'e yakin={item['closer_to_error_text_rate'] * 100:.2f}%, "
            f"n={item['total_audio']}"
        )

    print()
    print(f"Detay cikti: {OUTPUT_FILE}")


if __name__ == "__main__":
    main()
