import csv
import sys
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parents[1]
INPUT_FILES = [
    PROJECT_ROOT / "data" / "r1_pairs.csv",
    PROJECT_ROOT / "data" / "r2_pairs.csv",
    PROJECT_ROOT / "data" / "r3_pairs.csv",
]
OUTPUT_PATH = PROJECT_ROOT / "data" / "final_pairs.csv"

OUTPUT_COLUMNS = [
    "pair_id",
    "recorder",
    "person_id",
    "order",
    "correct_audio",
    "error_audio",
    "correct_text",
]


def read_pairs(path):
    if not path.exists():
        raise FileNotFoundError(f"Girdi CSV bulunamadi: {path}")

    with path.open("r", encoding="utf-8-sig", newline="") as file:
        reader = csv.DictReader(file)
        missing = set(OUTPUT_COLUMNS) - set(reader.fieldnames or [])
        if missing:
            missing_text = ", ".join(sorted(missing))
            raise ValueError(f"{path} eksik kolon(lar): {missing_text}")
        return list(reader)


def validate_audio_files(rows):
    missing_files = []

    for row in rows:
        for column in ("correct_audio", "error_audio"):
            audio_path = PROJECT_ROOT / row[column]
            if not audio_path.exists():
                missing_files.append(row[column])

    return sorted(set(missing_files))


def main():
    merged_rows = []

    for input_file in INPUT_FILES:
        merged_rows.extend(read_pairs(input_file))

    missing_files = validate_audio_files(merged_rows)
    if missing_files:
        print("Eksik ses dosyalari:")
        for missing_file in missing_files:
            print(missing_file)
        sys.exit(1)

    final_rows = []
    for index, row in enumerate(merged_rows, start=1):
        final_rows.append({
            "pair_id": index,
            "recorder": row["recorder"],
            "person_id": row["person_id"],
            "order": row["order"],
            "correct_audio": row["correct_audio"],
            "error_audio": row["error_audio"],
            "correct_text": row["correct_text"],
        })

    with OUTPUT_PATH.open("w", encoding="utf-8", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=OUTPUT_COLUMNS)
        writer.writeheader()
        writer.writerows(final_rows)

    print(f"Toplam cift sayisi: {len(final_rows)}")


if __name__ == "__main__":
    main()
