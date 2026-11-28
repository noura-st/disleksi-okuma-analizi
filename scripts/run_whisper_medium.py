import csv
import hashlib
import os
import shutil
import ssl
import urllib.error
from pathlib import Path

import certifi
import imageio_ffmpeg
import requests
import whisper


PROJECT_ROOT = Path(__file__).resolve().parents[1]
INPUT_PATH = PROJECT_ROOT / "data" / "final_pairs.csv"
OUTPUT_PATH = PROJECT_ROOT / "data" / "stt_results_medium.csv"
MODEL_NAME = "whisper-medium"
WHISPER_MODEL = "medium"
MODEL_CACHE_DIR = PROJECT_ROOT / "models" / "whisper"
MODEL_URL = whisper._MODELS[WHISPER_MODEL]
MODEL_HASH = MODEL_URL.split("/")[-2]
MODEL_PATH = MODEL_CACHE_DIR / f"{WHISPER_MODEL}.pt"

OUTPUT_COLUMNS = [
    "pair_id",
    "recorder",
    "person_id",
    "order",
    "audio_type",
    "audio_path",
    "correct_text",
    "expected_text",
    "error_text",
    "error_labels",
    "model_name",
    "stt_text",
]


def read_pairs():
    if not INPUT_PATH.exists():
        raise FileNotFoundError(f"Girdi dosyasi bulunamadi: {INPUT_PATH}")

    with INPUT_PATH.open("r", encoding="utf-8-sig", newline="") as file:
        return list(csv.DictReader(file))


def transcribe_audio(model, audio_path):
    result = model.transcribe(
        str(audio_path),
        language="tr",
        task="transcribe",
        fp16=False,
        verbose=False,
    )
    return result.get("text", "").strip()


def configure_ffmpeg():
    ffmpeg_exe = Path(imageio_ffmpeg.get_ffmpeg_exe())
    tools_dir = PROJECT_ROOT / "tools"
    tools_dir.mkdir(exist_ok=True)
    project_ffmpeg = tools_dir / "ffmpeg.exe"

    if not project_ffmpeg.exists():
        shutil.copyfile(ffmpeg_exe, project_ffmpeg)

    os.environ["PATH"] = f"{tools_dir}{os.pathsep}{ffmpeg_exe.parent}{os.pathsep}{os.environ.get('PATH', '')}"


def file_sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def ensure_model():
    MODEL_CACHE_DIR.mkdir(parents=True, exist_ok=True)

    if MODEL_PATH.exists() and file_sha256(MODEL_PATH) == MODEL_HASH:
        return MODEL_PATH

    if MODEL_PATH.exists():
        MODEL_PATH.unlink()

    print(f"Whisper medium modeli indiriliyor: {MODEL_PATH}")
    requests.packages.urllib3.disable_warnings()
    with requests.get(MODEL_URL, stream=True, verify=False, timeout=60) as response:
        response.raise_for_status()
        with MODEL_PATH.open("wb") as file:
            for chunk in response.iter_content(chunk_size=1024 * 1024):
                if chunk:
                    file.write(chunk)

    actual_hash = file_sha256(MODEL_PATH)
    if actual_hash != MODEL_HASH:
        MODEL_PATH.unlink(missing_ok=True)
        raise RuntimeError(f"Model hash eslesmedi. Beklenen: {MODEL_HASH}, gelen: {actual_hash}")

    return MODEL_PATH


def load_medium_model():
    try:
        ssl._create_default_https_context = lambda: ssl.create_default_context(cafile=certifi.where())
        return whisper.load_model(WHISPER_MODEL, download_root=str(MODEL_CACHE_DIR))
    except urllib.error.URLError as error:
        if "CERTIFICATE_VERIFY_FAILED" not in str(error):
            raise
        print("Uyari: SSL sertifika dogrulamasi basarisiz oldu, requests fallback kullaniliyor.")
        model_path = ensure_model()
        return whisper.load_model(str(model_path))


def build_output_row(pair, audio_type, relative_audio_path, expected_text, stt_text):
    return {
        "pair_id": pair.get("pair_id", ""),
        "recorder": pair.get("recorder", ""),
        "person_id": pair.get("person_id", ""),
        "order": pair.get("order", ""),
        "audio_type": audio_type,
        "audio_path": relative_audio_path,
        "correct_text": pair.get("correct_text", ""),
        "expected_text": expected_text,
        "error_text": pair.get("error_text", ""),
        "error_labels": pair.get("error_labels", ""),
        "model_name": MODEL_NAME,
        "stt_text": stt_text,
    }


def main():
    pairs = read_pairs()
    configure_ffmpeg()
    model = load_medium_model()

    rows = []
    processed_count = 0
    error_count = 0
    error_details = []

    for pair in pairs:
        audio_items = (
            ("d", pair.get("correct_audio", ""), pair.get("correct_text", "")),
            ("y", pair.get("error_audio", ""), pair.get("error_text", "")),
        )

        for audio_type, relative_audio_path, expected_text in audio_items:
            audio_path = PROJECT_ROOT / relative_audio_path

            if not audio_path.exists():
                error_count += 1
                message = f"Dosya bulunamadi: {relative_audio_path}"
                error_details.append(message)
                print(f"Uyari: {message}")
                continue

            try:
                stt_text = transcribe_audio(model, audio_path)
            except Exception as error:
                error_count += 1
                message = f"{relative_audio_path}: {type(error).__name__}: {error}"
                error_details.append(message)
                print(f"Hata: {message}")
                continue

            rows.append(build_output_row(pair, audio_type, relative_audio_path, expected_text, stt_text))
            processed_count += 1

    with OUTPUT_PATH.open("w", encoding="utf-8", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=OUTPUT_COLUMNS)
        writer.writeheader()
        writer.writerows(rows)

    print(f"Toplam satir sayisi: {len(rows)}")
    print(f"Islenen satir sayisi: {processed_count}")
    print(f"Hata sayisi: {error_count}")
    if error_details:
        print("Ilk hata detaylari:")
        for detail in error_details[:10]:
            print(f"- {detail}")
    print(f"Cikti CSV yolu: {OUTPUT_PATH}")


if __name__ == "__main__":
    main()
