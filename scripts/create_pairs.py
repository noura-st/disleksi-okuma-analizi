import csv
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parents[1]
LABELS_PATH = PROJECT_ROOT / "data" / "labels.csv"
PAIRS_PATH = PROJECT_ROOT / "data" / "pairs.csv"

KEY_COLUMNS = {"recorder", "person_id", "order"}
LABEL_COLUMNS = ("label", "type", "reading_type", "status")
AUDIO_COLUMNS = ("audio_file", "audio", "audio_path", "filename", "file_name", "path")
OUTPUT_COLUMNS = [
    "pair_id",
    "recorder",
    "person_id",
    "order",
    "correct_audio",
    "error_audio",
]


def read_labels():
    if not LABELS_PATH.exists():
        raise FileNotFoundError(f"labels.csv bulunamadi: {LABELS_PATH}")

    with LABELS_PATH.open("r", encoding="utf-8-sig", newline="") as file:
        reader = csv.DictReader(file)
        columns = set(reader.fieldnames or [])
        missing = KEY_COLUMNS - columns
        if missing:
            missing_text = ", ".join(sorted(missing))
            raise ValueError(f"labels.csv eksik kolon(lar): {missing_text}")

        label_column = first_existing_column(columns, LABEL_COLUMNS)
        audio_column = first_existing_column(columns, AUDIO_COLUMNS)

        if label_column is None:
            expected = ", ".join(LABEL_COLUMNS)
            raise ValueError(f"labels.csv icinde d/y kolonu bulunamadi. Beklenenlerden biri: {expected}")
        if audio_column is None:
            expected = ", ".join(AUDIO_COLUMNS)
            raise ValueError(f"labels.csv icinde ses dosyasi kolonu bulunamadi. Beklenenlerden biri: {expected}")

        return list(reader), label_column, audio_column


def first_existing_column(columns, candidates):
    for candidate in candidates:
        if candidate in columns:
            return candidate
    return None


def create_pairs(rows, label_column, audio_column):
    grouped = {}

    for row in rows:
        recorder = row["recorder"].strip().lower()
        person_id = row["person_id"].strip()
        order = row["order"].strip()
        label = row[label_column].strip().lower()
        audio = row[audio_column].strip()

        if label not in {"d", "y"}:
            continue

        key = (recorder, person_id, order)
        grouped.setdefault(key, {})[label] = audio

    pairs = []
    sorted_items = sorted(grouped.items(), key=lambda item: (
        item[0][0].lower(),
        int(item[0][1]) if item[0][1].isdigit() else item[0][1],
        int(item[0][2]) if item[0][2].isdigit() else item[0][2],
    ))

    for key, values in sorted_items:
        if "d" not in values or "y" not in values:
            continue

        recorder, person_id, order = key
        pairs.append({
            "pair_id": len(pairs) + 1,
            "recorder": recorder,
            "person_id": person_id,
            "order": order,
            "correct_audio": values["d"],
            "error_audio": values["y"],
        })

    return pairs


def write_pairs(pairs):
    PAIRS_PATH.parent.mkdir(parents=True, exist_ok=True)
    with PAIRS_PATH.open("w", encoding="utf-8", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=OUTPUT_COLUMNS)
        writer.writeheader()
        writer.writerows(pairs)


def main():
    labels, label_column, audio_column = read_labels()
    pairs = create_pairs(labels, label_column, audio_column)
    write_pairs(pairs)
    print(f"{len(pairs)} cift olusturuldu.")


if __name__ == "__main__":
    main()
