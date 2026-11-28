import csv
import re
from collections import defaultdict
from pathlib import Path


DATA_DIR = Path("data")

INPUT_FILES = {
    "base": DATA_DIR / "stt_results_base.csv",
    "small": DATA_DIR / "stt_results_small.csv",
    "medium": DATA_DIR / "stt_results_medium.csv",
    "google-stt": DATA_DIR / "stt_results_google.csv",
    "wav2vec2": DATA_DIR / "stt_results_wav2vec2.csv",
}

ALL_RESULTS_FILE = DATA_DIR / "all_model_results.csv"
SUMMARY_FILE = DATA_DIR / "model_summary.csv"
SUMMARY_BY_AUDIO_TYPE_FILE = DATA_DIR / "model_summary_by_audio_type.csv"
SUMMARY_D_FILE = DATA_DIR / "model_summary_audio_type_d.csv"
SUMMARY_Y_FILE = DATA_DIR / "model_summary_audio_type_y.csv"

ALL_RESULTS_COLUMNS = [
    "pair_id",
    "model_name",
    "audio_type",
    "correct_text",
    "stt_text",
    "wer",
    "cer",
    "exact_match",
]

SUMMARY_COLUMNS = [
    "model_name",
    "avg_wer",
    "avg_cer",
    "exact_match_rate",
    "total_audio",
]

SUMMARY_BY_AUDIO_TYPE_COLUMNS = [
    "audio_type",
    *SUMMARY_COLUMNS,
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


def word_error_rate(reference, hypothesis):
    reference_words = normalize_text(reference).split()
    hypothesis_words = normalize_text(hypothesis).split()

    if not reference_words:
        return 0.0 if not hypothesis_words else 1.0

    return edit_distance(reference_words, hypothesis_words) / len(reference_words)


def character_error_rate(reference, hypothesis):
    reference_chars = normalize_text(reference)
    hypothesis_chars = normalize_text(hypothesis)

    if not reference_chars:
        return 0.0 if not hypothesis_chars else 1.0

    return edit_distance(reference_chars, hypothesis_chars) / len(reference_chars)


def read_csv(path):
    with path.open("r", newline="", encoding="utf-8-sig") as csv_file:
        return list(csv.DictReader(csv_file))


def write_csv(path, rows, fieldnames):
    with path.open("w", newline="", encoding="utf-8-sig") as csv_file:
        writer = csv.DictWriter(csv_file, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


def mean(values):
    return sum(values) / len(values) if values else 0.0


def summarize(rows, extra_fields=None):
    extra_fields = extra_fields or {}
    grouped = defaultdict(list)

    for row in rows:
        grouped[row["model_name"]].append(row)

    summary_rows = []
    for model_name in sorted(grouped):
        model_rows = grouped[model_name]
        total_audio = len(model_rows)
        exact_matches = sum(1 for row in model_rows if row["exact_match"] == "1")

        summary_rows.append(
            {
                **extra_fields,
                "model_name": model_name,
                "avg_wer": f"{mean([float(row['wer']) for row in model_rows]):.6f}",
                "avg_cer": f"{mean([float(row['cer']) for row in model_rows]):.6f}",
                "exact_match_rate": f"{exact_matches / total_audio if total_audio else 0.0:.6f}",
                "total_audio": total_audio,
            }
        )

    return summary_rows


def evaluate_file(default_model_name, path):
    if not path.exists():
        raise FileNotFoundError(f"Girdi dosyasi bulunamadi: {path}")

    rows = []
    for row in read_csv(path):
        correct_text = row.get("correct_text", "")
        stt_text = row.get("stt_text", "")
        model_name = row.get("model_name") or default_model_name

        normalized_correct_text = normalize_text(correct_text)
        normalized_stt_text = normalize_text(stt_text)

        rows.append(
            {
                "pair_id": row.get("pair_id", ""),
                "model_name": model_name,
                "audio_type": row.get("audio_type", ""),
                "correct_text": correct_text,
                "stt_text": stt_text,
                "wer": f"{word_error_rate(correct_text, stt_text):.6f}",
                "cer": f"{character_error_rate(correct_text, stt_text):.6f}",
                "exact_match": (
                    "1" if normalized_stt_text == normalized_correct_text else "0"
                ),
            }
        )

    return rows


def print_best_models(summary_rows, title):
    if not summary_rows:
        print(f"\n{title}: sonuc yok")
        return

    best_wer = min(summary_rows, key=lambda row: float(row["avg_wer"]))
    best_cer = min(summary_rows, key=lambda row: float(row["avg_cer"]))
    best_exact = max(summary_rows, key=lambda row: float(row["exact_match_rate"]))

    print(f"\n{title}")
    print(
        "En dusuk WER: "
        f"{best_wer['model_name']} ({float(best_wer['avg_wer']):.6f})"
    )
    print(
        "En dusuk CER: "
        f"{best_cer['model_name']} ({float(best_cer['avg_cer']):.6f})"
    )
    print(
        "En yuksek Exact Match: "
        f"{best_exact['model_name']} ({float(best_exact['exact_match_rate']):.6f})"
    )


def main():
    all_results = []

    for model_name, path in INPUT_FILES.items():
        all_results.extend(evaluate_file(model_name, path))

    summary_rows = summarize(all_results)
    by_audio_type_rows = []

    for audio_type in ["d", "y"]:
        audio_rows = [row for row in all_results if row["audio_type"] == audio_type]
        by_audio_type_rows.extend(
            summarize(audio_rows, extra_fields={"audio_type": audio_type})
        )

    write_csv(ALL_RESULTS_FILE, all_results, ALL_RESULTS_COLUMNS)
    write_csv(SUMMARY_FILE, summary_rows, SUMMARY_COLUMNS)
    write_csv(
        SUMMARY_BY_AUDIO_TYPE_FILE,
        by_audio_type_rows,
        SUMMARY_BY_AUDIO_TYPE_COLUMNS,
    )
    write_csv(
        SUMMARY_D_FILE,
        [row for row in by_audio_type_rows if row["audio_type"] == "d"],
        SUMMARY_BY_AUDIO_TYPE_COLUMNS,
    )
    write_csv(
        SUMMARY_Y_FILE,
        [row for row in by_audio_type_rows if row["audio_type"] == "y"],
        SUMMARY_BY_AUDIO_TYPE_COLUMNS,
    )

    print(f"Yazildi: {ALL_RESULTS_FILE}")
    print(f"Yazildi: {SUMMARY_FILE}")
    print(f"Yazildi: {SUMMARY_BY_AUDIO_TYPE_FILE}")
    print(f"Yazildi: {SUMMARY_D_FILE}")
    print(f"Yazildi: {SUMMARY_Y_FILE}")

    print_best_models(summary_rows, "Genel en iyi modeller")
    print_best_models(
        [row for row in by_audio_type_rows if row["audio_type"] == "d"],
        "audio_type=d en iyi modeller",
    )
    print_best_models(
        [row for row in by_audio_type_rows if row["audio_type"] == "y"],
        "audio_type=y en iyi modeller",
    )


if __name__ == "__main__":
    main()
