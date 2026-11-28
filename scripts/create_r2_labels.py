import csv
from pathlib import Path

AUDIO_DIR = Path("audio_wav") / "r2"
SENTENCES_FILE = Path("data") / "sentences_r2.csv"
OUTPUT_FILE = Path("data") / "r2_labels.csv"


def read_sentences():
    if not SENTENCES_FILE.exists():
        raise SystemExit(f"Cümle dosyası bulunamadı: {SENTENCES_FILE}")

    with SENTENCES_FILE.open("r", newline="", encoding="utf-8-sig") as csv_file:
        reader = csv.DictReader(csv_file)
        return {row["sentence_id"]: row["text"] for row in reader}


def parse_sentence_id(audio_path):
    parts = audio_path.stem.split("_")

    if len(parts) != 4:
        print(f"Atlandı, dosya adı formata uymuyor: {audio_path.name}")
        return None

    recorder, person_id, sentence_id, reading_code = parts

    if recorder != "nt" or reading_code != "d":
        print(f"Atlandı, r2 doğru okuma formatı değil: {audio_path.name}")
        return None

    return sentence_id


def main():
    if not AUDIO_DIR.exists():
        raise SystemExit(f"Ses klasörü bulunamadı: {AUDIO_DIR}")

    sentences = read_sentences()
    d_files = sorted(AUDIO_DIR.glob("*_d.wav"))
    rows = []

    for audio_path in d_files:
        sentence_id = parse_sentence_id(audio_path)

        if sentence_id is None:
            continue

        text = sentences.get(sentence_id)

        if text is None:
            print(f"Eksik cümle: sentence_id={sentence_id}, dosya={audio_path.name}")
            continue

        rows.append(
            {
                "filepath": audio_path.as_posix(),
                "sentence_id": sentence_id,
                "text": text,
            }
        )

    OUTPUT_FILE.parent.mkdir(exist_ok=True)

    with OUTPUT_FILE.open("w", newline="", encoding="utf-8") as csv_file:
        fieldnames = ["filepath", "sentence_id", "text"]
        writer = csv.DictWriter(csv_file, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)

    print(f"Bulunan _d.wav sayısı: {len(d_files)}")
    print(f"Yazılan satır sayısı: {len(rows)}")
    print(f"Çıktı dosyası: {OUTPUT_FILE}")


if __name__ == "__main__":
    main()
