import csv
from collections import defaultdict
from pathlib import Path

LABELS_FILE = Path("data") / "labels.csv"
OUTPUT_FILE = Path("data") / "target_texts_template.csv"


def main():
    if not LABELS_FILE.exists():
        raise SystemExit(f"labels.csv bulunamadi: {LABELS_FILE}")

    groups = defaultdict(list)

    with LABELS_FILE.open("r", newline="", encoding="utf-8-sig") as csv_file:
        reader = csv.DictReader(csv_file)

        for row in reader:
            key = (
                row["recorder"].casefold(),
                row["person_id"],
                row["sentence_id"],
            )
            groups[key].append(row)

    OUTPUT_FILE.parent.mkdir(exist_ok=True)

    with OUTPUT_FILE.open("w", newline="", encoding="utf-8") as csv_file:
        fieldnames = [
            "recorder",
            "person_id",
            "sentence_id",
            "correct_audio_file",
            "error_audio_file",
            "text",
        ]
        writer = csv.DictWriter(csv_file, fieldnames=fieldnames)
        writer.writeheader()

        for recorder_key, person_id, sentence_id in sorted(groups):
            rows = groups[(recorder_key, person_id, sentence_id)]
            recorder = sorted({row["recorder"] for row in rows}, key=str.casefold)[0]
            correct_files = [
                row["audio_file"] for row in rows if row["reading_type"] == "correct"
            ]
            error_files = [
                row["audio_file"] for row in rows if row["reading_type"] == "error"
            ]
            existing_text = next(
                (row.get("text", "") for row in rows if row.get("text", "")),
                "",
            )

            writer.writerow(
                {
                    "recorder": recorder,
                    "person_id": person_id,
                    "sentence_id": sentence_id,
                    "correct_audio_file": " | ".join(correct_files),
                    "error_audio_file": " | ".join(error_files),
                    "text": existing_text,
                }
            )

    print(f"{len(groups)} hedef metin satiri yazildi: {OUTPUT_FILE}")


if __name__ == "__main__":
    main()
