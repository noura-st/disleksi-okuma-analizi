import csv
from pathlib import Path

LABELS_FILE = Path("data") / "r2_labels.csv"
OUTPUT_FILE = Path("data") / "r2_pairs.csv"


def parse_audio_path(filepath):
    audio_path = Path(filepath)
    parts = audio_path.stem.split("_")

    if len(parts) != 4:
        print(f"Atlandı, dosya adı formata uymuyor: {filepath}")
        return None

    recorder, person_id, order, reading_code = parts

    if recorder != "nt" or reading_code != "d":
        print(f"Atlandı, doğru r2 dosyası değil: {filepath}")
        return None

    return audio_path, recorder, person_id, order


def main():
    if not LABELS_FILE.exists():
        raise SystemExit(f"r2 labels dosyası bulunamadı: {LABELS_FILE}")

    rows = []
    missing_errors = []

    with LABELS_FILE.open("r", newline="", encoding="utf-8-sig") as csv_file:
        reader = csv.DictReader(csv_file)

        for label_row in reader:
            parsed = parse_audio_path(label_row["filepath"])

            if parsed is None:
                continue

            correct_audio, recorder, person_id, order = parsed
            error_audio = correct_audio.with_name(
                correct_audio.name.replace("_d.wav", "_y.wav")
            )

            if not error_audio.exists():
                missing_errors.append(error_audio.as_posix())
                print(f"Eksik _y.wav: {error_audio.as_posix()}")
                continue

            pair_id = f"{recorder}_{person_id}_{order}"

            rows.append(
                {
                    "pair_id": pair_id,
                    "recorder": recorder,
                    "person_id": person_id,
                    "order": order,
                    "correct_audio": correct_audio.as_posix(),
                    "error_audio": error_audio.as_posix(),
                    "correct_text": label_row["text"],
                }
            )

    rows.sort(key=lambda row: int(row["order"]))

    OUTPUT_FILE.parent.mkdir(exist_ok=True)

    with OUTPUT_FILE.open("w", newline="", encoding="utf-8") as csv_file:
        fieldnames = [
            "pair_id",
            "recorder",
            "person_id",
            "order",
            "correct_audio",
            "error_audio",
            "correct_text",
        ]
        writer = csv.DictWriter(csv_file, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)

    print(f"Oluşturulan çift sayısı: {len(rows)}")
    print(f"Eksik _y.wav sayısı: {len(missing_errors)}")
    print(f"Çıktı dosyası: {OUTPUT_FILE}")


if __name__ == "__main__":
    main()
