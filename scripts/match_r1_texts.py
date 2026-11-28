import csv
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parents[1]
PAIRS_PATH = PROJECT_ROOT / "data" / "pairs.csv"
SENTENCES_PATH = PROJECT_ROOT / "data" / "sentences_r1.csv"
OUTPUT_PATH = PROJECT_ROOT / "data" / "pairs_r1_with_text.csv"

OUTPUT_COLUMNS = [
    "pair_id",
    "recorder",
    "person_id",
    "order",
    "correct_audio",
    "error_audio",
    "correct_text",
]


def read_csv(path):
    if not path.exists():
        raise FileNotFoundError(f"Dosya bulunamadi: {path}")

    with path.open("r", encoding="utf-8-sig", newline="") as file:
        return list(csv.DictReader(file))


def main():
    pairs = read_csv(PAIRS_PATH)
    sentences = read_csv(SENTENCES_PATH)
    sentence_by_order = {
        row["order"].strip(): row["correct_text"].strip()
        for row in sentences
    }

    matched_rows = []

    for pair in pairs:
        recorder = pair["recorder"].strip()
        order = pair["order"].strip()

        if recorder.lower() != "b":
            continue

        correct_text = sentence_by_order.get(order)
        if correct_text is None:
            continue

        matched_rows.append({
            "pair_id": pair["pair_id"],
            "recorder": recorder,
            "person_id": pair["person_id"],
            "order": order,
            "correct_audio": pair["correct_audio"],
            "error_audio": pair["error_audio"],
            "correct_text": correct_text,
        })

    with OUTPUT_PATH.open("w", encoding="utf-8", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=OUTPUT_COLUMNS)
        writer.writeheader()
        writer.writerows(matched_rows)

    print(f"{len(matched_rows)} satir eslesti.")


if __name__ == "__main__":
    main()
