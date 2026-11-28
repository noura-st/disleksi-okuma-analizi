"""Demo pipeline for error-label detection and exercise recommendation."""

from pathlib import Path
import sys

PROJECT_ROOT = Path(__file__).resolve().parents[1]
if str(PROJECT_ROOT) not in sys.path:
    sys.path.insert(0, str(PROJECT_ROOT))

from scripts.detect_error_label import detect_error_label
from scripts.exercise_recommender import recommend_exercise


DEMO_CASES = [
    {
        "name": "harf_atlama",
        "correct_text": "Kitapları çantama koydum.",
        "stt_text": "Kitapları çantama koydm.",
    },
    {
        "name": "harf_degistirme",
        "correct_text": "Defterimi çantadan çıkardım.",
        "stt_text": "Tefterimi çantadan çıkardım.",
    },
    {
        "name": "harf_yer_degistirme",
        "correct_text": "Kalemi masanın üstüne bıraktım.",
        "stt_text": "Kameli masanın üstüne bıraktım.",
    },
]


def run_demo(correct_text, stt_text):
    predicted_error_label = detect_error_label(correct_text, stt_text)
    recommendation = recommend_exercise(predicted_error_label)

    print("Beklenen metin:")
    print(correct_text)
    print()
    print("STT çıktısı:")
    print(stt_text)
    print()
    print("Tahmin edilen hata türü:")
    print(predicted_error_label)
    print()
    print("Egzersiz adı:")
    print(recommendation["exercise_title"])
    print()
    print("Açıklama:")
    print(recommendation["explanation"])
    print()
    print("Talimat:")
    print(recommendation["instruction"])
    print()
    print("Örnek:")
    print(recommendation["example"])


def main():
    for index, case in enumerate(DEMO_CASES, start=1):
        print("=" * 60)
        print(f"Demo {index}: {case['name']}")
        print("=" * 60)
        run_demo(case["correct_text"], case["stt_text"])
        print()


if __name__ == "__main__":
    main()
