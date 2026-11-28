import csv
import traceback
from pathlib import Path

from google.cloud import speech


PROJECT_ROOT = Path(__file__).resolve().parents[1]
INPUT_PATH = PROJECT_ROOT / "data" / "final_pairs.csv"
OUTPUT_PATH = PROJECT_ROOT / "data" / "stt_results_google.csv"
MODEL_NAME = "google-stt"

OUTPUT_COLUMNS = [
    "pair_id",
    "recorder",
    "person_id",
    "order",
    "audio_type",
    "audio_path",
    "correct_text",
    "expected_text",
    "model_name",
    "model_transcript",
]


def read_pairs():
    if not INPUT_PATH.exists():
        raise FileNotFoundError(f"Girdi dosyasi bulunamadi: {INPUT_PATH}")

    with INPUT_PATH.open("r", encoding="utf-8-sig", newline="") as file:
        return list(csv.DictReader(file))


def transcribe_audio(client, audio_path):
    content = audio_path.read_bytes()
    audio = speech.RecognitionAudio(content=content)
    config = speech.RecognitionConfig(
        encoding=speech.RecognitionConfig.AudioEncoding.LINEAR16,
        sample_rate_hertz=16000,
        language_code="tr-TR",
        audio_channel_count=1,
        enable_automatic_punctuation=True,
    )

    response = client.recognize(config=config, audio=audio)
    return " ".join(
        result.alternatives[0].transcript.strip()
        for result in response.results
        if result.alternatives
    ).strip()


def main():
    pairs = read_pairs()
    client = speech.SpeechClient()

    rows = []
    processed_count = 0
    error_count = 0
    error_details = []

    for pair in pairs:
        audio_items = (
            ("d", pair["correct_audio"], pair["correct_text"]),
            ("y", pair["error_audio"], pair.get("error_text", "")),
        )

        for audio_type, relative_audio_path, expected_text in audio_items:
            audio_path = PROJECT_ROOT / relative_audio_path

            if not audio_path.exists():
                error_count += 1
                detail = {
                    "audio_path": relative_audio_path,
                    "error_type": "FileNotFoundError",
                    "message": f"Dosya bulunamadi: {audio_path}",
                    "traceback": "",
                }
                error_details.append(detail)
                if len(error_details) <= 5:
                    print_error_detail(detail)
                continue

            try:
                model_transcript = transcribe_audio(client, audio_path)
            except Exception as error:
                error_count += 1
                detail = {
                    "audio_path": relative_audio_path,
                    "error_type": type(error).__name__,
                    "message": str(error),
                    "traceback": traceback.format_exc(),
                }
                error_details.append(detail)
                if len(error_details) <= 5:
                    print_error_detail(detail)
                continue

            rows.append({
                "pair_id": pair["pair_id"],
                "recorder": pair["recorder"],
                "person_id": pair["person_id"],
                "order": pair["order"],
                "audio_type": audio_type,
                "audio_path": relative_audio_path,
                "correct_text": pair["correct_text"],
                "expected_text": expected_text,
                "model_name": MODEL_NAME,
                "model_transcript": model_transcript,
            })
            processed_count += 1

    with OUTPUT_PATH.open("w", encoding="utf-8", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=OUTPUT_COLUMNS)
        writer.writeheader()
        writer.writerows(rows)

    print(f"Toplam islenen ses sayisi: {processed_count}")
    print(f"Hata sayisi: {error_count}")
    print(f"Cikti CSV yolu: {OUTPUT_PATH}")
    if error_details:
        print("Ilk 5 hata detayi:")
        for detail in error_details[:5]:
            print_error_detail(detail)


def print_error_detail(detail):
    print("----- HATA DETAYI -----")
    print(f"Dosya: {detail['audio_path']}")
    print(f"Hata tipi: {detail['error_type']}")
    print(f"Hata mesaji: {detail['message']}")
    if detail["traceback"]:
        print("Traceback:")
        print(detail["traceback"].rstrip())


if __name__ == "__main__":
    main()
