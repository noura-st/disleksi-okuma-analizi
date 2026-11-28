import csv
import re
from pathlib import Path

LABELS_FILE = Path("data") / "labels.csv"
RESULTS_FILE = Path("results") / "tiny_results.csv"
METRICS_FILE = Path("results") / "tiny_metrics.txt"

TEXT_COLUMN_CANDIDATES = [
    "text",
    "real_text",
    "true_text",
    "ground_truth",
    "reference",
    "sentence_text",
    "correct_text",
    "target_text",
]


def normalize_text(text):
    text = text.casefold()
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


def find_text_column(fieldnames):
    for column in TEXT_COLUMN_CANDIDATES:
        if column in fieldnames:
            return column
    return None


def write_and_print(message):
    METRICS_FILE.parent.mkdir(exist_ok=True)
    METRICS_FILE.write_text(message, encoding="utf-8")
    print(message)


def main():
    if not LABELS_FILE.exists():
        raise SystemExit(f"labels.csv bulunamadi: {LABELS_FILE}")

    if not RESULTS_FILE.exists():
        raise SystemExit(f"tiny_results.csv bulunamadi: {RESULTS_FILE}")

    labels = read_csv(LABELS_FILE)
    results = read_csv(RESULTS_FILE)

    if not labels:
        raise SystemExit("labels.csv bos.")

    text_column = find_text_column(labels[0].keys())
    if text_column is None:
        available_columns = ", ".join(labels[0].keys())
        message = (
            "HATA: labels.csv icinde gercek metin kolonu bulunamadi.\n"
            f"Mevcut kolonlar: {available_columns}\n"
            "Beklenen kolon adlarindan biri: "
            f"{', '.join(TEXT_COLUMN_CANDIDATES)}\n"
        )
        write_and_print(message)
        raise SystemExit(1)

    references = {
        row["audio_file"]: row[text_column]
        for row in labels
        if row.get("audio_file") and row.get(text_column, "").strip()
    }
    predictions = {
        row["audio_file"]: row.get("transcription", "")
        for row in results
        if row.get("audio_file")
    }

    common_files = sorted(set(references) & set(predictions))
    missing_predictions = sorted(set(references) - set(predictions))
    empty_reference_count = len(labels) - len(references)

    if not common_files:
        message = (
            "HATA: Degerlendirilecek dolu gercek metin bulunamadi.\n"
            f"Text kolonu: {text_column}\n"
            f"Bos referans sayisi: {empty_reference_count}\n"
            "labels.csv icindeki text kolonunu gercek metinlerle doldurduktan "
            "sonra tekrar calistirin.\n"
        )
        write_and_print(message)
        raise SystemExit(1)

    total_word_errors = 0
    total_words = 0
    total_char_errors = 0
    total_chars = 0

    for audio_file in common_files:
        reference = normalize_text(references[audio_file])
        prediction = normalize_text(predictions[audio_file])

        reference_words = reference.split()
        prediction_words = prediction.split()

        total_word_errors += edit_distance(reference_words, prediction_words)
        total_words += len(reference_words)

        total_char_errors += edit_distance(reference, prediction)
        total_chars += len(reference)

    wer = total_word_errors / total_words if total_words else 0.0
    cer = total_char_errors / total_chars if total_chars else 0.0

    metrics_text = (
        f"Toplam dosya sayisi: {len(common_files)}\n"
        f"WER: {wer:.4f}\n"
        f"CER: {cer:.4f}\n"
    )

    if missing_predictions:
        metrics_text += f"Eksik tahmin sayisi: {len(missing_predictions)}\n"

    if empty_reference_count:
        metrics_text += f"Bos referans sayisi: {empty_reference_count}\n"

    write_and_print(metrics_text)


if __name__ == "__main__":
    main()
