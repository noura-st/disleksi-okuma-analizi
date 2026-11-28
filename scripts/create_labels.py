import csv
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parents[1]
AUDIO_WAV_DIR = PROJECT_ROOT / "audio_wav"
LABELS_PATH = PROJECT_ROOT / "data" / "labels.csv"

OUTPUT_COLUMNS = [
    "audio_file",
    "recorder",
    "person_id",
    "order",
    "reading_type",
]


def parse_audio_name(audio_path):
    parts = audio_path.stem.split("_")
    if len(parts) != 4:
        return None

    recorder, person_id, order, reading_type = parts
    reading_type = reading_type.lower()

    if reading_type not in {"d", "y"}:
        return None

    return {
        "audio_file": audio_path.relative_to(PROJECT_ROOT).as_posix(),
        "recorder": recorder,
        "person_id": person_id,
        "order": order,
        "reading_type": reading_type,
    }


def sort_key(row):
    person_id = row["person_id"]
    order = row["order"]

    return (
        row["recorder"].lower(),
        int(person_id) if person_id.isdigit() else person_id,
        int(order) if order.isdigit() else order,
        row["reading_type"],
        row["audio_file"].lower(),
    )


def create_labels():
    if not AUDIO_WAV_DIR.exists():
        raise FileNotFoundError(f"audio_wav klasoru bulunamadi: {AUDIO_WAV_DIR}")

    rows = []
    skipped = []

    for audio_path in AUDIO_WAV_DIR.rglob("*.wav"):
        row = parse_audio_name(audio_path)
        if row is None:
            skipped.append(audio_path.relative_to(PROJECT_ROOT).as_posix())
            continue
        rows.append(row)

    rows.sort(key=sort_key)
    return rows, skipped


def write_labels(rows):
    LABELS_PATH.parent.mkdir(parents=True, exist_ok=True)
    with LABELS_PATH.open("w", encoding="utf-8", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=OUTPUT_COLUMNS)
        writer.writeheader()
        writer.writerows(rows)


def main():
    rows, skipped = create_labels()
    write_labels(rows)

    print(f"{len(rows)} etiket olusturuldu.")
    if skipped:
        print(f"{len(skipped)} dosya atlandi.")


if __name__ == "__main__":
    main()
