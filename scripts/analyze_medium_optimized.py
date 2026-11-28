import csv
import re
from collections import defaultdict
from pathlib import Path


DATA_DIR = Path("data")
INPUT_FILE = DATA_DIR / "stt_results_medium_optimized.csv"
ERROR_LABEL_ANALYSIS_FILE = DATA_DIR / "medium_error_label_analysis.csv"
AUDIO_TYPE_ANALYSIS_FILE = DATA_DIR / "medium_audio_type_analysis.csv"
PERSON_ANALYSIS_FILE = DATA_DIR / "medium_person_analysis.csv"

ERROR_LABEL_COLUMNS = [
    "error_label",
    "record_count",
    "wer",
    "cer",
    "exact_match_percent",
    "exact_match_count",
    "avg_word_error_count",
    "avg_char_error_count",
]

AUDIO_TYPE_COLUMNS = [
    "audio_type",
    "record_count",
    "wer",
    "cer",
    "exact_match_percent",
    "exact_match_count",
]

PERSON_COLUMNS = [
    "recorder",
    "person_id",
    "record_count",
    "wer",
    "cer",
    "exact_match_percent",
    "exact_match_count",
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


def write_csv(path, rows, fieldnames):
    with path.open("w", newline="", encoding="utf-8-sig") as csv_file:
        writer = csv.DictWriter(csv_file, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


def split_labels(value):
    return [label.strip() for label in (value or "").split(",") if label.strip()]


def row_stats(row):
    reference = normalize_text(row.get("expected_text", ""))
    prediction = normalize_text(row.get("stt_text", ""))

    reference_words = reference.split()
    prediction_words = prediction.split()

    if reference_words:
        word_errors = edit_distance(reference_words, prediction_words)
        word_total = len(reference_words)
    else:
        word_errors = 0 if not prediction_words else 1
        word_total = 1

    if reference:
        char_errors = edit_distance(reference, prediction)
        char_total = len(reference)
    else:
        char_errors = 0 if not prediction else 1
        char_total = 1

    return {
        "word_errors": word_errors,
        "word_total": word_total,
        "char_errors": char_errors,
        "char_total": char_total,
        "exact_match": reference == prediction,
    }


def summarize_rows(rows, extra_fields=None, include_averages=False):
    extra_fields = extra_fields or {}
    record_count = len(rows)
    word_errors = 0
    word_total = 0
    char_errors = 0
    char_total = 0
    exact_match_count = 0

    for row in rows:
        stats = row_stats(row)
        word_errors += stats["word_errors"]
        word_total += stats["word_total"]
        char_errors += stats["char_errors"]
        char_total += stats["char_total"]
        exact_match_count += 1 if stats["exact_match"] else 0

    exact_match_percent = (
        (exact_match_count / record_count) * 100 if record_count else 0.0
    )

    output = {
        **extra_fields,
        "record_count": record_count,
        "wer": f"{word_errors / word_total if word_total else 0.0:.6f}",
        "cer": f"{char_errors / char_total if char_total else 0.0:.6f}",
        "exact_match_percent": f"{exact_match_percent:.2f}",
        "exact_match_count": exact_match_count,
    }

    if include_averages:
        output["avg_word_error_count"] = (
            f"{word_errors / record_count if record_count else 0.0:.6f}"
        )
        output["avg_char_error_count"] = (
            f"{char_errors / record_count if record_count else 0.0:.6f}"
        )

    return output


def build_error_label_analysis(rows):
    grouped = defaultdict(list)

    for row in rows:
        if row.get("audio_type") != "y":
            continue

        for label in split_labels(row.get("error_labels", "")):
            grouped[label].append(row)

    return [
        summarize_rows(label_rows, {"error_label": label}, include_averages=True)
        for label, label_rows in sorted(grouped.items())
    ]


def build_audio_type_analysis(rows):
    grouped = defaultdict(list)

    for row in rows:
        grouped[row.get("audio_type", "")].append(row)

    return [
        summarize_rows(type_rows, {"audio_type": audio_type})
        for audio_type, type_rows in sorted(grouped.items())
    ]


def build_person_analysis(rows):
    grouped = defaultdict(list)

    for row in rows:
        grouped[(row.get("recorder", ""), row.get("person_id", ""))].append(row)

    return [
        summarize_rows(
            person_rows,
            {"recorder": recorder, "person_id": person_id},
        )
        for (recorder, person_id), person_rows in sorted(
            grouped.items(), key=lambda item: (item[0][0], int(item[0][1]))
        )
    ]


def print_extremes(error_label_rows):
    if not error_label_rows:
        print("Hata turu analizi icin satir bulunamadi.")
        return

    lowest_wer = min(error_label_rows, key=lambda row: float(row["wer"]))
    highest_wer = max(error_label_rows, key=lambda row: float(row["wer"]))
    lowest_cer = min(error_label_rows, key=lambda row: float(row["cer"]))
    highest_cer = max(error_label_rows, key=lambda row: float(row["cer"]))
    highest_exact = max(
        error_label_rows, key=lambda row: float(row["exact_match_percent"])
    )
    lowest_exact = min(
        error_label_rows, key=lambda row: float(row["exact_match_percent"])
    )

    print("Hata turu ozeti:")
    print(
        "En dusuk WER: "
        f"{lowest_wer['error_label']} ({float(lowest_wer['wer']):.6f})"
    )
    print(
        "En yuksek WER: "
        f"{highest_wer['error_label']} ({float(highest_wer['wer']):.6f})"
    )
    print(
        "En dusuk CER: "
        f"{lowest_cer['error_label']} ({float(lowest_cer['cer']):.6f})"
    )
    print(
        "En yuksek CER: "
        f"{highest_cer['error_label']} ({float(highest_cer['cer']):.6f})"
    )
    print(
        "Exact Match en yuksek: "
        f"{highest_exact['error_label']} "
        f"({float(highest_exact['exact_match_percent']):.2f}%)"
    )
    print(
        "Exact Match en dusuk: "
        f"{lowest_exact['error_label']} "
        f"({float(lowest_exact['exact_match_percent']):.2f}%)"
    )


def main():
    if not INPUT_FILE.exists():
        raise SystemExit(f"Girdi dosyasi bulunamadi: {INPUT_FILE}")

    rows = read_csv(INPUT_FILE)

    error_label_rows = build_error_label_analysis(rows)
    audio_type_rows = build_audio_type_analysis(rows)
    person_rows = build_person_analysis(rows)

    write_csv(ERROR_LABEL_ANALYSIS_FILE, error_label_rows, ERROR_LABEL_COLUMNS)
    write_csv(AUDIO_TYPE_ANALYSIS_FILE, audio_type_rows, AUDIO_TYPE_COLUMNS)
    write_csv(PERSON_ANALYSIS_FILE, person_rows, PERSON_COLUMNS)

    print(f"Yazildi: {ERROR_LABEL_ANALYSIS_FILE}")
    print(f"Yazildi: {AUDIO_TYPE_ANALYSIS_FILE}")
    print(f"Yazildi: {PERSON_ANALYSIS_FILE}")
    print()
    print_extremes(error_label_rows)


if __name__ == "__main__":
    main()
