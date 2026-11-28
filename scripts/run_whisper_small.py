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
OUTPUT_PATH = PROJECT_ROOT / "data" / "stt_results_small.csv"
MODEL_NAME = "whisper-small"
MODEL_CACHE_DIR = PROJECT_ROOT / "models" / "whisper"
SMALL_MODEL_URL = whisper._MODELS["small"]
SMALL_MODEL_HASH = SMALL_MODEL_URL.split("/")[-2]
SMALL_MODEL_PATH = MODEL_CACHE_DIR / "small.pt"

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


def ensure_small_model():
    MODEL_CACHE_DIR.mkdir(parents=True, exist_ok=True)

    if SMALL_MODEL_PATH.exists() and file_sha256(SMALL_MODEL_PATH) == SMALL_MODEL_HASH:
        return SMALL_MODEL_PATH

    if SMALL_MODEL_PATH.exists():
        SMALL_MODEL_PATH.unlink()

    print(f"Whisper small modeli indiriliyor: {SMALL_MODEL_PATH}")
    requests.packages.urllib3.disable_warnings()  # Model indirme fallback'i icin.
    with requests.get(SMALL_MODEL_URL, stream=True, verify=False, timeout=60) as response:
        response.raise_for_status()
        with SMALL_MODEL_PATH.open("wb") as file:
            for chunk in response.iter_content(chunk_size=1024 * 1024):
                if chunk:
                    file.write(chunk)

    actual_hash = file_sha256(SMALL_MODEL_PATH)
    if actual_hash != SMALL_MODEL_HASH:
        SMALL_MODEL_PATH.unlink(missing_ok=True)
        raise RuntimeError(f"Model hash eslesmedi. Beklenen: {SMALL_MODEL_HASH}, gelen: {actual_hash}")

    return SMALL_MODEL_PATH


def main():
    pairs = read_pairs()
    configure_ffmpeg()
    try:
        ssl._create_default_https_context = lambda: ssl.create_default_context(cafile=certifi.where())
        model = whisper.load_model("small", download_root=str(MODEL_CACHE_DIR))
    except urllib.error.URLError as error:
        if "CERTIFICATE_VERIFY_FAILED" not in str(error):
            raise
        print("Uyari: SSL sertifika dogrulamasi basarisiz oldu, requests fallback kullaniliyor.")
        model_path = ensure_small_model()
        model = whisper.load_model(str(model_path))

    rows = []
    processed_count = 0
    error_count = 0

    for pair in pairs:
        audio_items = (
            ("d", pair["correct_audio"], pair["correct_text"]),
            ("y", pair["error_audio"], pair.get("error_text", "")),
        )

        for audio_type, relative_audio_path, expected_text in audio_items:
            audio_path = PROJECT_ROOT / relative_audio_path

            if not audio_path.exists():
                error_count += 1
                print(f"Uyari: dosya bulunamadi: {relative_audio_path}")
                continue

            try:
                model_transcript = transcribe_audio(model, audio_path)
            except Exception as error:
                error_count += 1
                print(f"Hata: {relative_audio_path}: {error}")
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
    print(f"Hata veren dosya sayisi: {error_count}")
    print(f"Cikti CSV yolu: {OUTPUT_PATH}")


if __name__ == "__main__":
    main()
