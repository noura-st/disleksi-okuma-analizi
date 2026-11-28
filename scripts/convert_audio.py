import subprocess
from pathlib import Path

import imageio_ffmpeg


PROJECT_ROOT = Path(__file__).resolve().parents[1]
INPUT_DIR = PROJECT_ROOT / "audio_raw"
OUTPUT_DIR = PROJECT_ROOT / "audio_wav"

SUPPORTED_FORMATS = {".m4a", ".mp3", ".ogg", ".wav", ".aac"}


def convert_audio(audio_path, ffmpeg_exe):
    relative_path = audio_path.relative_to(INPUT_DIR)
    output_path = OUTPUT_DIR / relative_path.with_suffix(".wav")
    output_path.parent.mkdir(parents=True, exist_ok=True)

    command = [
        ffmpeg_exe,
        "-y",
        "-i",
        str(audio_path),
        "-ar",
        "16000",
        "-ac",
        "1",
        str(output_path),
    ]

    subprocess.run(command, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    print(f"Donusturuldu: {relative_path.as_posix()} -> {output_path.relative_to(PROJECT_ROOT).as_posix()}")


def main():
    if not INPUT_DIR.exists():
        raise FileNotFoundError(f"audio_raw klasoru bulunamadi: {INPUT_DIR}")

    ffmpeg_exe = imageio_ffmpeg.get_ffmpeg_exe()
    audio_files = sorted(
        path for path in INPUT_DIR.rglob("*")
        if path.is_file() and path.suffix.lower() in SUPPORTED_FORMATS
    )

    converted = 0
    failed = 0

    for audio_path in audio_files:
        try:
            convert_audio(audio_path, ffmpeg_exe)
            converted += 1
        except subprocess.CalledProcessError as error:
            failed += 1
            message = error.stderr.decode("utf-8", errors="replace").strip()
            print(f"Hata: {audio_path.relative_to(INPUT_DIR).as_posix()}")
            if message:
                print(message.splitlines()[-1])

    print(f"Toplam {converted} ses dosyasi wav formatina cevrildi.")
    if failed:
        print(f"{failed} ses dosyasi cevrilemedi.")


if __name__ == "__main__":
    main()
