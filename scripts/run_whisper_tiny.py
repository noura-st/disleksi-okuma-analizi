import csv
import os
import shutil
from pathlib import Path


def add_ffmpeg_to_path():
    if shutil.which("ffmpeg") and shutil.which("ffprobe"):
        return

    local_app_data = os.environ.get("LOCALAPPDATA")
    if not local_app_data:
        return

    winget_root = Path(local_app_data) / "Microsoft" / "WinGet" / "Packages"
    if not winget_root.exists():
        return

    for ffmpeg_path in winget_root.rglob("ffmpeg.exe"):
        bin_dir = ffmpeg_path.parent
        if (bin_dir / "ffprobe.exe").exists():
            os.environ["PATH"] = f"{bin_dir}{os.pathsep}{os.environ.get('PATH', '')}"
            return


add_ffmpeg_to_path()

try:
    import whisper
except ImportError as exc:
    raise SystemExit(
        "whisper paketi bulunamadi. Kurmak icin: pip install openai-whisper"
    ) from exc

AUDIO_DIR = Path("audio_wav")
OUTPUT_DIR = Path("results")
OUTPUT_FILE = OUTPUT_DIR / "tiny_results.csv"
MODEL_NAME = "tiny"


def main():
    if not AUDIO_DIR.exists():
        raise SystemExit(f"Ses klasoru bulunamadi: {AUDIO_DIR}")

    wav_files = sorted(AUDIO_DIR.rglob("*.wav"))
    OUTPUT_DIR.mkdir(exist_ok=True)

    model = whisper.load_model(MODEL_NAME)

    with OUTPUT_FILE.open("w", newline="", encoding="utf-8") as csv_file:
        fieldnames = ["audio_file", "transcription"]
        writer = csv.DictWriter(csv_file, fieldnames=fieldnames)
        writer.writeheader()

        for index, audio_path in enumerate(wav_files, start=1):
            relative_path = audio_path.relative_to(AUDIO_DIR).as_posix()
            print(f"[{index}/{len(wav_files)}] Isleniyor: {relative_path}")

            result = model.transcribe(str(audio_path), language="tr", fp16=False)
            transcription = result["text"].strip()

            writer.writerow(
                {
                    "audio_file": relative_path,
                    "transcription": transcription,
                }
            )
            csv_file.flush()

    print(f"{len(wav_files)} dosya yazildi: {OUTPUT_FILE}")


if __name__ == "__main__":
    main()
