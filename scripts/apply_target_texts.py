import csv
from pathlib import Path

LABELS_FILE = Path("data") / "labels.csv"
TARGET_TEXTS_FILE = Path("data") / "target_texts_template.csv"


def read_csv(path):
    with path.open("r", newline="", encoding="utf-8-sig") as csv_file:
        return list(csv.DictReader(csv_file))


def make_key(row):
    return (
        row["recorder"].casefold(),
        row["person_id"],
        row["sentence_id"],
    )


def main():
    if not LABELS_FILE.exists():
        raise SystemExit(f"labels.csv bulunamadi: {LABELS_FILE}")

    if not TARGET_TEXTS_FILE.exists():
        raise SystemExit(f"hedef metin dosyasi bulunamadi: {TARGET_TEXTS_FILE}")

    labels = read_csv(LABELS_FILE)
    target_rows = read_csv(TARGET_TEXTS_FILE)

    text_by_key = {
        make_key(row): row["text"].strip()
        for row in target_rows
        if row.get("text", "").strip()
    }

    if not text_by_key:
        raise SystemExit(
            "target_texts_template.csv icinde dolu text alani yok. "
            "Once text kolonunu gercek hedef metinlerle doldurun."
        )

    updated_count = 0
    fieldnames = list(labels[0].keys())

    if "text" not in fieldnames:
        fieldnames.append("text")

    for row in labels:
        text = text_by_key.get(make_key(row))
        if text:
            row["text"] = text
            updated_count += 1
        elif "text" not in row:
            row["text"] = ""

    with LABELS_FILE.open("w", newline="", encoding="utf-8") as csv_file:
        writer = csv.DictWriter(csv_file, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(labels)

    print(f"{updated_count} labels.csv satiri text ile guncellendi.")


if __name__ == "__main__":
    main()
