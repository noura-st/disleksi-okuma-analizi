import csv
import re
from collections import defaultdict
from pathlib import Path


DATA_DIR = Path("data")

INPUT_FILES = [
    DATA_DIR / "stt_results_google.csv",
    DATA_DIR / "stt_results_small.csv",
    DATA_DIR / "stt_results_medium.csv",
    DATA_DIR / "stt_results_base.csv",
    DATA_DIR / "stt_results_wav2vec2.csv",
]

SUMMARY_FILE = DATA_DIR / "model_comparison_summary.csv"
BY_AUDIO_TYPE_FILE = DATA_DIR / "model_comparison_by_audio_type.csv"
BY_ERROR_LABEL_FILE = DATA_DIR / "model_comparison_by_error_label.csv"

ERROR_LABELS = [
    "harf_degistirme",
    "harf_atlama",
    "harf_yer_degistirme",
    "harf_ekleme",
    "hece_atlama",
    "hece_ekleme",
    "sert_yumusak_ses",
    "kelime_degistirme",
]

SUMMARY_COLUMNS = [
    "model_name",
    "wer",
    "cer",
    "exact_match_rate",
    "exact_match_percent",
    "exact_match_count",
    "total_audio",
]

BY_AUDIO_TYPE_COLUMNS = [
    "model_name",
    "audio_type",
    "wer",
    "cer",
    "exact_match_rate",
    "exact_match_percent",
    "exact_match_count",
    "total_audio",
]

BY_ERROR_LABEL_COLUMNS = [
    "model_name",
    "error_label",
    "wer",
    "cer",
    "exact_match_rate",
    "exact_match_percent",
    "exact_match_count",
    "total_audio",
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


def summarize_rows(rows, extra_fields=None):
    extra_fields = extra_fields or {}
    total_audio = len(rows)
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

    exact_match_rate = exact_match_count / total_audio if total_audio else 0.0

    return {
        **extra_fields,
        "wer": f"{word_errors / word_total if word_total else 0.0:.6f}",
        "cer": f"{char_errors / char_total if char_total else 0.0:.6f}",
        "exact_match_rate": f"{exact_match_rate:.6f}",
        "exact_match_percent": f"{exact_match_rate * 100:.2f}",
        "exact_match_count": exact_match_count,
        "total_audio": total_audio,
    }


def load_all_results():
    all_rows = []

    for input_file in INPUT_FILES:
        if not input_file.exists():
            raise FileNotFoundError(f"Girdi dosyasi bulunamadi: {input_file}")

        rows = read_csv(input_file)
        missing_columns = [
            column
            for column in ["model_name", "audio_type", "expected_text", "stt_text"]
            if column not in (rows[0].keys() if rows else [])
        ]

        if missing_columns:
            raise ValueError(
                f"{input_file} icinde eksik kolon var: {', '.join(missing_columns)}"
            )

        all_rows.extend(rows)

    return all_rows


def build_summary(all_rows):
    grouped = defaultdict(list)
    for row in all_rows:
        grouped[row["model_name"]].append(row)

    return [
        summarize_rows(rows, {"model_name": model_name})
        for model_name, rows in sorted(grouped.items())
    ]


def build_by_audio_type(all_rows):
    grouped = defaultdict(list)
    for row in all_rows:
        grouped[(row["model_name"], row["audio_type"])].append(row)

    return [
        summarize_rows(rows, {"model_name": model_name, "audio_type": audio_type})
        for (model_name, audio_type), rows in sorted(grouped.items())
    ]


def build_by_error_label(all_rows):
    grouped = defaultdict(list)

    for row in all_rows:
        if row.get("audio_type") != "y":
            continue

        row_labels = set(split_labels(row.get("error_labels", "")))
        for label in ERROR_LABELS:
            if label in row_labels:
                grouped[(row["model_name"], label)].append(row)

    output_rows = []
    models = sorted({row["model_name"] for row in all_rows})
    for model_name in models:
        for label in ERROR_LABELS:
            output_rows.append(
                summarize_rows(
                    grouped.get((model_name, label), []),
                    {"model_name": model_name, "error_label": label},
                )
            )

    return output_rows


def ranking_key(row):
    return (
        float(row["wer"]),
        float(row["cer"]),
        -float(row["exact_match_rate"]),
    )


def print_ranking(summary_rows):
    ranked = sorted(summary_rows, key=ranking_key)

    print("Genel siralama:")
    for index, row in enumerate(ranked, start=1):
        print(
            f"{index}. {row['model_name']} "
            f"(WER={float(row['wer']):.6f}, "
            f"CER={float(row['cer']):.6f}, "
            f"Exact Match={float(row['exact_match_percent']):.2f}% / "
            f"{row['exact_match_count']})"
        )

    best = ranked[0]
    print()
    print(f"En iyi model: {best['model_name']}")
    print(
        "Neden: siralama olcutune gore en dusuk WER degerine sahip. "
        f"WER={float(best['wer']):.6f}, CER={float(best['cer']):.6f}, "
        f"Exact Match={float(best['exact_match_percent']):.2f}%."
    )


def main():
    all_rows = load_all_results()

    summary_rows = build_summary(all_rows)
    by_audio_type_rows = build_by_audio_type(all_rows)
    by_error_label_rows = build_by_error_label(all_rows)

    write_csv(SUMMARY_FILE, summary_rows, SUMMARY_COLUMNS)
    write_csv(BY_AUDIO_TYPE_FILE, by_audio_type_rows, BY_AUDIO_TYPE_COLUMNS)
    write_csv(BY_ERROR_LABEL_FILE, by_error_label_rows, BY_ERROR_LABEL_COLUMNS)

    print(f"Yazildi: {SUMMARY_FILE}")
    print(f"Yazildi: {BY_AUDIO_TYPE_FILE}")
    print(f"Yazildi: {BY_ERROR_LABEL_FILE}")
    print()
    print_ranking(summary_rows)


if __name__ == "__main__":
    main()
