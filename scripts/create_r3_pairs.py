import csv
from pathlib import Path

AUDIO_DIR = Path("audio_wav") / "r3"
SENTENCES_FILE = Path("data") / "sentences_r3.csv"
OUTPUT_FILE = Path("data") / "r3_pairs.csv"
RECORDER = "n"


def read_sentences():
    if not SENTENCES_FILE.exists():
        raise SystemExit(f"r3 cümle dosyası bulunamadı: {SENTENCES_FILE}")

    with SENTENCES_FILE.open("r", newline="", encoding="utf-8-sig") as csv_file:
        reader = csv.DictReader(csv_file)
        return {row["sentence_id"]: row["text"] for row in reader}


def parse_correct_audio(audio_path):
    parts = audio_path.stem.split("_")

    if len(parts) != 4:
        print(f"Atlandı, dosya adı formata uymuyor: {audio_path.name}")
        return None

    recorder, person_id, sentence_id, reading_code = parts

    if recorder != RECORDER or reading_code != "d":
        print(f"Atlandı, r3 doğru okuma formatı değil: {audio_path.name}")
        return None

    return person_id, sentence_id


def main():
    if not AUDIO_DIR.exists():
        raise SystemExit(f"r3 ses klasörü bulunamadı: {AUDIO_DIR}")

    sentences = read_sentences()
    rows = []

    for correct_audio in sorted(AUDIO_DIR.glob("*_d.wav")):
        parsed = parse_correct_audio(correct_audio)

        if parsed is None:
            continue

        person_id, sentence_id = parsed
        error_audio = correct_audio.with_name(
            correct_audio.name.replace("_d.wav", "_y.wav")
        )

        if not error_audio.exists():
            print(f"Eksik _y.wav: {error_audio.as_posix()}")
            continue

        correct_text = sentences.get(sentence_id)

        if correct_text is None:
            print(f"Eksik cümle metni: sentence_id={sentence_id}")
            continue

        pair_id = f"{RECORDER}_{person_id}_{sentence_id}"

        rows.append(
            {
                "pair_id": pair_id,
                "recorder": RECORDER,
                "person_id": person_id,
                "order": sentence_id,
                "correct_audio": correct_audio.as_posix(),
                "error_audio": error_audio.as_posix(),
                "correct_text": correct_text,
            }
        )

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
    print(f"Çıktı dosyası: {OUTPUT_FILE}")


if __name__ == "__main__":
    main()
