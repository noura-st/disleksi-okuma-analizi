import csv
from pathlib import Path

r1_SOURCE_FALLBACK = Path("data") / "pairs_r1_with_text.csv"
SOURCE_FILES = [
    Path("data") / "r1_pairs.csv",
    Path("data") / "r2_pairs.csv",
    Path("data") / "r3_pairs.csv",
]
OUTPUT_FILE = Path("data") / "final_pairs.csv"

FIELDNAMES = [
    "pair_id",
    "recorder",
    "person_id",
    "order",
    "correct_audio",
    "error_audio",
    "correct_text",
]


def ensure_r1_pairs_file():
    r1_file = SOURCE_FILES[0]

    if r1_file.exists():
        return

    if not r1_SOURCE_FALLBACK.exists():
        raise SystemExit(
            f"Büşra pairs dosyası bulunamadı: {r1_file} "
            f"ve yedek dosya da yok: {r1_SOURCE_FALLBACK}"
        )

    with r1_SOURCE_FALLBACK.open("r", newline="", encoding="utf-8-sig") as source:
        rows = list(csv.DictReader(source))

    with r1_file.open("w", newline="", encoding="utf-8") as target:
        writer = csv.DictWriter(target, fieldnames=FIELDNAMES)
        writer.writeheader()
        writer.writerows({field: row.get(field, "") for field in FIELDNAMES} for row in rows)

    print(f"Oluşturuldu: {r1_file}")


def existing_path_value(path_value):
    path = Path(path_value)

    if path.exists():
        return path.as_posix()

    audio_prefixed = Path("audio_wav") / path

    if audio_prefixed.exists():
        return audio_prefixed.as_posix()

    return path.as_posix()


def path_exists(path_value):
    path = Path(path_value)
    return path.exists() or (Path("audio_wav") / path).exists()


def read_source_rows(source_file):
    if not source_file.exists():
        raise SystemExit(f"Kaynak dosya bulunamadı: {source_file}")

    with source_file.open("r", newline="", encoding="utf-8-sig") as csv_file:
        reader = csv.DictReader(csv_file)

        if not reader.fieldnames:
            raise SystemExit(f"Kaynak dosya boş: {source_file}")

        missing_columns = [field for field in FIELDNAMES if field not in reader.fieldnames]

        if missing_columns:
            raise SystemExit(
                f"{source_file} içinde eksik kolon var: {', '.join(missing_columns)}"
            )

        return list(reader)


def main():
    ensure_r1_pairs_file()

    final_rows = []

    for source_file in SOURCE_FILES:
        for row in read_source_rows(source_file):
            correct_audio = row["correct_audio"].strip()
            error_audio = row["error_audio"].strip()

            if not correct_audio or not path_exists(correct_audio):
                print(f"Eksik correct_audio: {correct_audio} ({source_file})")
                continue

            if not error_audio or not path_exists(error_audio):
                print(f"Eksik error_audio: {error_audio} ({source_file})")
                continue

            final_rows.append(
                {
                    "pair_id": str(len(final_rows) + 1),
                    "recorder": row["recorder"],
                    "person_id": row["person_id"],
                    "order": row["order"],
                    "correct_audio": existing_path_value(correct_audio),
                    "error_audio": existing_path_value(error_audio),
                    "correct_text": row["correct_text"],
                }
            )

    OUTPUT_FILE.parent.mkdir(exist_ok=True)

    with OUTPUT_FILE.open("w", newline="", encoding="utf-8") as csv_file:
        writer = csv.DictWriter(csv_file, fieldnames=FIELDNAMES)
        writer.writeheader()
        writer.writerows(final_rows)

    print(f"Toplam çift sayısı: {len(final_rows)}")
    print(f"Çıktı dosyası: {OUTPUT_FILE}")


if __name__ == "__main__":
    main()
