"""Mobile backend API for the reading analysis pipeline.

Endpoint:
    POST /analyze-reading

Form data:
    audio_file: WAV audio file
    correct_text: expected correct text

Run:
    python -m uvicorn scripts.end_to_end_demo:app --host 0.0.0.0 --port 8000
"""

import json
import random
import tempfile
import subprocess
import wave
from pathlib import Path

import numpy as np
import whisper
from fastapi import FastAPI, File, Form, HTTPException, Query, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import HTMLResponse

from scripts.detect_error_label import detect_error_label
from scripts.exercise_recommender import recommend_exercise
from scripts.run_whisper_medium_optimized import denoise_audio


PROJECT_ROOT = Path(__file__).resolve().parents[1]
MODEL_CACHE_DIR = PROJECT_ROOT / "models" / "whisper"
READING_SENTENCES_PATH = PROJECT_ROOT / "data" / "reading_sentences.json"
FINAL_ERROR_LABELS = {
    "harf_degistirme",
    "harf_yer_degistirme",
    "harf_atlama",
    "harf_ekleme",
    "kelime_degistirme",
}

app = FastAPI(title="Reading Analysis API", version="1.0.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

_whisper_model = None
_reading_sentences = None
WHISPER_MODEL_NAME = "small"
WHISPER_LANGUAGE = "tr"
WHISPER_TEMPERATURE = 0
WHISPER_BEAM_SIZE = 5
USE_DENOISE_AUDIO = True
SAMPLE_RATE = 16000


def get_whisper_model():
    global _whisper_model
    if _whisper_model is None:
        _whisper_model = whisper.load_model(WHISPER_MODEL_NAME, download_root=str(MODEL_CACHE_DIR))
    return _whisper_model


def get_reading_sentences():
    global _reading_sentences
    if _reading_sentences is None:
        if not READING_SENTENCES_PATH.exists():
            raise HTTPException(status_code=500, detail="reading_sentences.json bulunamadi.")

        with READING_SENTENCES_PATH.open("r", encoding="utf-8") as file:
            sentences = json.load(file)

        invalid_labels = sorted(
            {
                item.get("error_label")
                for item in sentences
                if item.get("error_label") not in FINAL_ERROR_LABELS
            }
        )
        if invalid_labels:
            raise HTTPException(
                status_code=500,
                detail=f"Modelde olmayan error_label bulundu: {', '.join(invalid_labels)}",
            )

        _reading_sentences = sentences

    return _reading_sentences


def resample_audio(audio, source_rate, target_rate=SAMPLE_RATE):
    if source_rate == target_rate or len(audio) == 0:
        return audio.astype(np.float32)

    duration = len(audio) / source_rate
    target_length = max(1, int(round(duration * target_rate)))
    source_positions = np.linspace(0, len(audio) - 1, num=len(audio))
    target_positions = np.linspace(0, len(audio) - 1, num=target_length)
    resampled = np.interp(target_positions, source_positions, audio)
    return resampled.astype(np.float32)


def load_wav_audio_normalized(audio_file):
    with wave.open(str(audio_file), "rb") as wav_file:
        channels = wav_file.getnchannels()
        sample_width = wav_file.getsampwidth()
        sample_rate = wav_file.getframerate()
        frames = wav_file.readframes(wav_file.getnframes())

    if sample_width == 1:
        audio = (np.frombuffer(frames, dtype=np.uint8).astype(np.float32) - 128) / 128
    elif sample_width == 2:
        audio = np.frombuffer(frames, dtype=np.int16).astype(np.float32) / 32768.0
    elif sample_width == 4:
        audio = np.frombuffer(frames, dtype=np.int32).astype(np.float32) / 2147483648.0
    else:
        raise ValueError(f"Desteklenmeyen WAV bit derinligi: {sample_width * 8}")

    if channels > 1:
        audio = audio.reshape(-1, channels).mean(axis=1)

    return resample_audio(audio, sample_rate)


def load_audio_normalized(audio_path):
    audio_path = Path(audio_path)
    if audio_path.suffix.casefold() == ".wav":
        return load_wav_audio_normalized(audio_path)

    try:
        import imageio_ffmpeg

        ffmpeg_path = imageio_ffmpeg.get_ffmpeg_exe()
        command = [
            ffmpeg_path,
            "-nostdin",
            "-threads",
            "0",
            "-i",
            str(audio_path),
            "-f",
            "f32le",
            "-ac",
            "1",
            "-acodec",
            "pcm_f32le",
            "-ar",
            str(SAMPLE_RATE),
            "-",
        ]
        completed = subprocess.run(
            command,
            check=True,
            capture_output=True,
        )
        return np.frombuffer(completed.stdout, np.float32).flatten()
    except Exception as exc:
        raise ValueError(
            "WAV disi ses dosyasi 16kHz mono WAV'a cevrilemedi. "
            "MP3/M4A/WebM icin ffmpeg decode islemi basarisiz oldu."
        ) from exc


def transcribe_optimized(audio_path):
    audio = load_audio_normalized(Path(audio_path))
    optimized_audio = denoise_audio(audio) if USE_DENOISE_AUDIO else audio
    model = get_whisper_model()
    result = model.transcribe(
        optimized_audio,
        language=WHISPER_LANGUAGE,
        temperature=WHISPER_TEMPERATURE,
        beam_size=WHISPER_BEAM_SIZE,
        fp16=False,
    )
    return result["text"].strip()


@app.get("/health")
def health_check():
    return {"status": "ok", "service": "reading-analysis-api"}


@app.get("/random-sentence")
def random_sentence(
    error_label: str | None = Query(default=None),
    sub_type: str | None = Query(default=None),
    difficulty: str | None = Query(default=None),
):
    sentences = get_reading_sentences()

    if error_label and error_label not in FINAL_ERROR_LABELS:
        raise HTTPException(
            status_code=400,
            detail=f"Desteklenmeyen error_label: {error_label}",
        )

    matches = []
    for item in sentences:
        if error_label and item.get("error_label") != error_label:
            continue
        if sub_type and item.get("sub_type") != sub_type:
            continue
        if difficulty and item.get("difficulty") != difficulty:
            continue
        matches.append(item)

    if not matches:
        raise HTTPException(status_code=404, detail="Filtrelere uygun cumle bulunamadi.")

    return random.choice(matches)


@app.get("/old-test", response_class=HTMLResponse)
def test_page():
    return """
<!doctype html>
<html lang="tr">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Reading Analysis API Test</title>
  <style>
    body {
      font-family: Arial, sans-serif;
      max-width: 760px;
      margin: 32px auto;
      padding: 0 16px;
      color: #1f2937;
      background: #f8fafc;
    }
    main {
      background: white;
      border: 1px solid #e5e7eb;
      border-radius: 8px;
      padding: 24px;
    }
    label {
      display: block;
      margin-top: 16px;
      margin-bottom: 6px;
      font-weight: 700;
    }
    input, textarea, button {
      width: 100%;
      box-sizing: border-box;
      font: inherit;
    }
    textarea {
      min-height: 90px;
      resize: vertical;
      padding: 10px;
    }
    input {
      padding: 10px;
      background: #fff;
    }
    button {
      margin-top: 18px;
      padding: 12px;
      border: 0;
      border-radius: 6px;
      background: #2563eb;
      color: white;
      font-weight: 700;
      cursor: pointer;
    }
    button:disabled {
      background: #94a3b8;
      cursor: wait;
    }
    pre {
      white-space: pre-wrap;
      overflow-wrap: anywhere;
      background: #111827;
      color: #f9fafb;
      padding: 16px;
      border-radius: 6px;
      min-height: 120px;
    }
  </style>
</head>
<body>
  <main>
    <h1>Okuma Analizi Test</h1>
    <form id="analysis-form">
      <label for="audio_file">Ses dosyası</label>
      <input id="audio_file" name="audio_file" type="file" accept=".wav,audio/wav" required />

      <label for="correct_text">Doğru metin</label>
      <textarea id="correct_text" name="correct_text" required>Kitapları çantama koydum.</textarea>

      <button id="submit-button" type="submit">Analiz Et</button>
    </form>

    <h2>Sonuç</h2>
    <pre id="result">Henüz analiz yapılmadı.</pre>
  </main>

  <script>
    const form = document.getElementById("analysis-form");
    const button = document.getElementById("submit-button");
    const result = document.getElementById("result");

    form.addEventListener("submit", async (event) => {
      event.preventDefault();
      button.disabled = true;
      result.textContent = "Analiz ediliyor...";

      try {
        const response = await fetch("/analyze-reading", {
          method: "POST",
          body: new FormData(form),
        });
        const payload = await response.json();
        result.textContent = JSON.stringify(payload, null, 2);
      } catch (error) {
        result.textContent = "Hata: " + error;
      } finally {
        button.disabled = false;
      }
    });
  </script>
</body>
</html>
"""


@app.get("/legacy-test", response_class=HTMLResponse)
def reading_test_page():
    return """
<!doctype html>
<html lang="tr">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Okuma Analizi Test</title>
  <style>
    body {
      font-family: Arial, sans-serif;
      max-width: 780px;
      margin: 32px auto;
      padding: 0 16px;
      color: #1f2937;
      background: #f8fafc;
    }
    main, section {
      background: #ffffff;
      border: 1px solid #e5e7eb;
      border-radius: 8px;
      padding: 24px;
      margin-bottom: 16px;
    }
    h1, h2 {
      margin-top: 0;
    }
    label {
      display: block;
      margin-top: 16px;
      margin-bottom: 6px;
      font-weight: 700;
    }
    input, textarea, button {
      width: 100%;
      box-sizing: border-box;
      font: inherit;
    }
    textarea {
      min-height: 88px;
      resize: vertical;
      padding: 10px;
    }
    input {
      padding: 10px;
      background: #ffffff;
    }
    button {
      margin-top: 14px;
      padding: 12px;
      border: 0;
      border-radius: 6px;
      background: #2563eb;
      color: #ffffff;
      font-weight: 700;
      cursor: pointer;
    }
    button:disabled {
      background: #94a3b8;
      cursor: wait;
    }
    .row {
      display: grid;
      grid-template-columns: 1fr 1fr;
      gap: 12px;
    }
    .danger {
      background: #dc2626;
    }
    .status {
      margin-top: 10px;
      color: #475569;
      font-size: 14px;
    }
    audio {
      width: 100%;
      margin-top: 12px;
    }
    pre {
      white-space: pre-wrap;
      overflow-wrap: anywhere;
      background: #111827;
      color: #f9fafb;
      padding: 16px;
      border-radius: 6px;
      min-height: 160px;
    }
  </style>
</head>
<body>
  <main>
    <h1>Okuma Analizi Test</h1>
    <label for="correct_text">Doğru metin</label>
    <textarea id="correct_text" required>Kitapları çantama koydum.</textarea>
  </main>

  <section>
    <h2>Mikrofonla kayıt</h2>
    <div class="row">
      <button id="start-recording" type="button">Kaydı Başlat</button>
      <button id="stop-recording" class="danger" type="button" disabled>Kaydı Durdur</button>
    </div>
    <audio id="recorded-audio" controls hidden></audio>
    <div id="recording-status" class="status">Henüz kayıt alınmadı.</div>
    <label for="capture_audio_file">Mikrofon çalışmazsa kayıt dosyası seç</label>
    <input id="capture_audio_file" type="file" accept="audio/*,.wav,.mp3,.m4a,.webm" capture />
    <div class="status">Tarayıcı mikrofon izni vermezse buradan telefon/PC ses kaydını seçebilirsin.</div>
  </section>

  <section>
    <h2>Dosya seçerek test</h2>
    <label for="audio_file">Ses dosyası</label>
    <input id="audio_file" type="file" accept=".wav,.mp3,.m4a,.webm,audio/*" />
    <div class="status">WAV, MP3 veya M4A seçebilirsin. Backend sesi 16kHz mono hale getirir.</div>
  </section>

  <section>
    <button id="submit-button" type="button">Analiz Et</button>
    <h2>Sonuç</h2>
    <pre id="result">Henüz analiz yapılmadı.</pre>
  </section>

  <script>
    const fileInput = document.getElementById("audio_file");
    const captureFileInput = document.getElementById("capture_audio_file");
    const correctText = document.getElementById("correct_text");
    const startButton = document.getElementById("start-recording");
    const stopButton = document.getElementById("stop-recording");
    const submitButton = document.getElementById("submit-button");
    const result = document.getElementById("result");
    const recordingStatus = document.getElementById("recording-status");
    const recordedAudio = document.getElementById("recorded-audio");

    let mediaRecorder = null;
    let recordedChunks = [];
    let recordedBlob = null;

    function chooseMimeType() {
      const candidates = [
        "audio/webm;codecs=opus",
        "audio/webm",
        "audio/mp4",
        "audio/wav"
      ];
      if (!window.MediaRecorder) {
        return "";
      }
      for (const candidate of candidates) {
        if (MediaRecorder.isTypeSupported(candidate)) {
          return candidate;
        }
      }
      return "";
    }

    function microphoneErrorMessage(error) {
      if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
        return "Bu tarayıcı mikrofon kaydını desteklemiyor. Dosya seçerek test et.";
      }
      if (!window.isSecureContext) {
        return "Mikrofon için güvenli adres gerekir. http://127.0.0.1:8000/ veya http://localhost:8000/ kullan.";
      }
      if (error && error.name === "NotAllowedError") {
        return "Mikrofon izni reddedildi. Tarayıcı adres çubuğundaki izinlerden mikrofonu aç veya dosya seç.";
      }
      if (error && error.name === "NotFoundError") {
        return "Mikrofon bulunamadı. Cihaza mikrofon bağlı mı kontrol et veya dosya seç.";
      }
      if (error && error.name === "NotReadableError") {
        return "Mikrofon başka bir uygulama tarafından kullanılıyor olabilir. Diğer uygulamaları kapat veya dosya seç.";
      }
      return "Mikrofon hatası: " + error;
    }

    startButton.addEventListener("click", async () => {
      try {
        if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia || !window.MediaRecorder) {
          recordingStatus.textContent = microphoneErrorMessage(null);
          return;
        }

        const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
        recordedChunks = [];
        recordedBlob = null;
        const mimeType = chooseMimeType();
        mediaRecorder = mimeType
          ? new MediaRecorder(stream, { mimeType })
          : new MediaRecorder(stream);

        mediaRecorder.addEventListener("dataavailable", (event) => {
          if (event.data && event.data.size > 0) {
            recordedChunks.push(event.data);
          }
        });

        mediaRecorder.addEventListener("stop", async () => {
          recordedBlob = new Blob(recordedChunks, { type: mediaRecorder.mimeType || "audio/webm" });
          recordedAudio.src = URL.createObjectURL(recordedBlob);
          recordedAudio.hidden = false;
          recordingStatus.textContent = "Kayıt hazır. Analiz Et butonuna basabilirsin.";
          stream.getTracks().forEach((track) => track.stop());
          saveCurrentRecording(recordedAudioBlob);
          saveCurrentRecording(recordedAudioBlob);
        });

        mediaRecorder.start();
        startButton.disabled = true;
        stopButton.disabled = false;
        recordingStatus.textContent = "Kayıt alınıyor...";
      } catch (error) {
        recordingStatus.textContent = microphoneErrorMessage(error);
      }
    });

    stopButton.addEventListener("click", () => {
      if (mediaRecorder && mediaRecorder.state !== "inactive") {
        mediaRecorder.stop();
      }
      startButton.disabled = false;
      stopButton.disabled = true;
    });

    submitButton.addEventListener("click", async () => {
      submitButton.disabled = true;
      result.textContent = "Analiz ediliyor...";

      try {
        const formData = new FormData();
        const selectedFile = fileInput.files[0];
        const capturedFile = captureFileInput.files[0];

        if (selectedFile) {
          formData.append("audio_file", selectedFile);
        } else if (capturedFile) {
          formData.append("audio_file", capturedFile);
        } else if (recordedBlob) {
          formData.append("audio_file", recordedBlob, "microphone_recording.webm");
        } else {
          result.textContent = "Lütfen mikrofonla kayıt al veya ses dosyası seç.";
          submitButton.disabled = false;
          return;
        }

        formData.append("correct_text", correctText.value);

        const response = await fetch("/analyze-reading", {
          method: "POST",
          body: formData,
        });
        const payload = await response.json();

        if (!response.ok) {
          result.textContent = JSON.stringify(payload, null, 2);
          return;
        }

        const recommendation = payload.exercise_recommendation || {};
        result.textContent =
          "STT çıktısı:\\n" + (payload.stt_text || "") +
          "\\n\\nTahmin edilen hata türü:\\n" + (payload.predicted_error_label || "") +
          "\\n\\nEgzersiz adı:\\n" + (recommendation.exercise_title || "") +
          "\\n\\nAçıklama:\\n" + (recommendation.explanation || "") +
          "\\n\\nTalimat:\\n" + (recommendation.instruction || "") +
          "\\n\\nÖrnek:\\n" + (recommendation.example || "");
      } catch (error) {
        result.textContent = "Hata: " + error;
      } finally {
        submitButton.disabled = false;
      }
    });
  </script>
</body>
</html>
"""


@app.get("/", response_class=HTMLResponse)
@app.get("/test", response_class=HTMLResponse)
@app.get("/mobile-test", response_class=HTMLResponse)
def mobile_test_page():
    return """
<!doctype html>
<html lang="tr">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Okuma Seansı</title>
  <style>
    body { font-family: Arial, sans-serif; max-width: 760px; margin: 24px auto; padding: 0 16px; background: #f8fafc; color: #1f2937; }
    main, section { background: #fff; border: 1px solid #e5e7eb; border-radius: 8px; padding: 20px; margin-bottom: 14px; }
    button, input { width: 100%; box-sizing: border-box; font: inherit; }
    input { padding: 10px; }
    button { margin-top: 12px; padding: 12px; border: 0; border-radius: 6px; background: #2563eb; color: #fff; font-weight: 700; }
    button:disabled { background: #94a3b8; }
    .row { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; }
    .sentence { font-size: 22px; line-height: 1.45; font-weight: 700; }
    .status { color: #475569; font-size: 14px; }
    audio { width: 100%; margin-top: 12px; }
    progress { width: 100%; height: 18px; margin-top: 10px; }
    pre { white-space: pre-wrap; overflow-wrap: anywhere; background: #111827; color: #f9fafb; padding: 16px; border-radius: 6px; }
    details { border-top: 1px solid #e5e7eb; padding-top: 10px; margin-top: 10px; }
  </style>
</head>
<body>
  <main>
    <h1>Okuma Seansı</h1>
    <p id="progress" class="status">0 / 10 cümle tamamlandı.</p>
    <h2>Okunacak Cümle</h2>
    <p id="sentence" class="sentence">Cümle yükleniyor...</p>
    <button id="newSentence">Yeni Cümle Getir</button>
  </main>
  <section>
    <h2>Ses Gönder</h2>
  </section>
  <section>
    <h2>Mikrofonla Kayıt</h2>
    <div class="row">
      <button id="startRecording" type="button">Kaydı Başlat</button>
      <button id="stopRecording" type="button" disabled>Kaydı Durdur</button>
    </div>
    <audio id="recordedAudio" controls hidden></audio>
    <p id="recordingStatus" class="status">Henüz kayıt alınmadı.</p>
  </section>
  <section>
    <h2>Dosya Seçerek Test</h2>
    <input id="audioFile" type="file" accept=".wav,.mp3,.m4a,.webm,audio/*" />
    <button id="saveFileRecording" type="button">Dosyayı Bu Cümle İçin Kaydet</button>
    <button id="analyze" type="button" hidden>Analizi Başlat</button>
    <progress id="analysisProgress" value="0" max="10" hidden></progress>
    <pre id="message">Hazır.</pre>
  </section>
  <section id="summarySection" hidden>
    <h2>Genel Analiz</h2>
    <pre id="summary"></pre>
    <div id="details"></div>
  </section>
  <script>
    const limit = 10;
    let currentSentence = null;
    let sessionResults = [];
    const sentenceEl = document.getElementById("sentence");
    const progressEl = document.getElementById("progress");
    const messageEl = document.getElementById("message");
    const audioFile = document.getElementById("audioFile");
    const analyzeButton = document.getElementById("analyze");
    const saveFileRecordingButton = document.getElementById("saveFileRecording");
    const analysisProgress = document.getElementById("analysisProgress");
    const startRecordingButton = document.getElementById("startRecording");
    const stopRecordingButton = document.getElementById("stopRecording");
    const recordingStatus = document.getElementById("recordingStatus");
    const recordedAudio = document.getElementById("recordedAudio");
    const summarySection = document.getElementById("summarySection");
    const summaryEl = document.getElementById("summary");
    const detailsEl = document.getElementById("details");
    let mediaRecorder = null;
    let recordedChunks = [];
    let recordedAudioBlob = null;

    async function getSentence() {
      if (sessionResults.length >= limit) {
        sentenceEl.textContent = "10 kayıt tamamlandı.";
        messageEl.textContent = "Analizi Başlat butonuna bas.";
        return;
      }
      const response = await fetch("/random-sentence");
      currentSentence = await response.json();
      sentenceEl.textContent = currentSentence.sentence;
      messageEl.textContent = "Cümleyi oku, ses dosyasını seç ve Analiz Et.";
      audioFile.value = "";
      recordedAudioBlob = null;
      recordedChunks = [];
      recordedAudio.hidden = true;
      recordingStatus.textContent = "Henüz kayıt alınmadı.";
    }

    function updateProgress() {
      progressEl.textContent = `${sessionResults.length} / ${limit} cümle tamamlandı.`;
    }

    function mostCommon(values) {
      const counts = {};
      for (const value of values.filter(Boolean)) counts[value] = (counts[value] || 0) + 1;
      return Object.entries(counts).sort((a, b) => b[1] - a[1])[0] || ["yok", 0];
    }

    async function saveCurrentRecording(audioBlob) {
      if (!currentSentence || !audioBlob || sessionResults.length >= limit) {
        return;
      }

      sessionResults.push({
        sentence_id: currentSentence.id,
        shown_sentence: currentSentence.sentence,
        audio_blob: audioBlob,
        stt_text: "",
        predicted_error_label: "",
        sub_type: currentSentence.sub_type,
        exercise_recommendation: {},
      });

      updateProgress();
      if (sessionResults.length >= limit) {
        sentenceEl.textContent = "10 kayıt tamamlandı.";
        messageEl.textContent = "Analizi Başlat butonuna bas.";
        analyzeButton.hidden = false;
        saveFileRecordingButton.disabled = true;
        startRecordingButton.disabled = true;
        return;
      }

      messageEl.textContent = "Kayıt tamamlandı. Sonraki cümleye geçildi.";
      await getSentence();
    }

    function showSummary() {
      const labelCounts = {};
      const exercises = new Map();
      for (const row of sessionResults) {
        labelCounts[row.predicted_error_label] = (labelCounts[row.predicted_error_label] || 0) + 1;
        const exercise = row.exercise_recommendation || {};
        if (exercise.exercise_title) exercises.set(exercise.exercise_title, exercise);
      }
      const [topLabel] = mostCommon(sessionResults.map((row) => row.predicted_error_label));
      const [topSubType] = mostCommon(sessionResults.map((row) => row.sub_type));
      summarySection.hidden = false;
      summaryEl.textContent = JSON.stringify({
        toplam_okunan_cumle_sayisi: sessionResults.length,
        en_sik_gorulen_hata_turu: topLabel,
        en_cok_zorlanilan_sub_type: topSubType,
        hata_turlerine_gore_dagilim: labelCounts,
        onerilen_egzersizler: Array.from(exercises.values()),
      }, null, 2);
      detailsEl.innerHTML = sessionResults.map((row, index) => `
        <details>
          <summary>${index + 1}. ${row.shown_sentence}</summary>
          <p><strong>STT çıktısı:</strong> ${row.stt_text}</p>
          <p><strong>Tahmin edilen hata türü:</strong> ${row.predicted_error_label}</p>
          <p><strong>Sub type:</strong> ${row.sub_type}</p>
          <p><strong>Egzersiz önerisi:</strong> ${(row.exercise_recommendation || {}).exercise_title || ""}</p>
        </details>
      `).join("");
    }

    function chooseMimeType() {
      const candidates = ["audio/webm;codecs=opus", "audio/webm", "audio/mp4", "audio/wav"];
      if (!window.MediaRecorder) return "";
      return candidates.find((candidate) => MediaRecorder.isTypeSupported(candidate)) || "";
    }

    startRecordingButton.addEventListener("click", async () => {
      try {
        if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia || !window.MediaRecorder) {
          recordingStatus.textContent = "Bu tarayıcı mikrofon kaydını desteklemiyor.";
          return;
        }

        const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
        recordedChunks = [];
        recordedAudioBlob = null;
        audioFile.value = "";

        const mimeType = chooseMimeType();
        mediaRecorder = mimeType ? new MediaRecorder(stream, { mimeType }) : new MediaRecorder(stream);

        mediaRecorder.addEventListener("dataavailable", (event) => {
          if (event.data && event.data.size > 0) {
            recordedChunks.push(event.data);
          }
        });

        mediaRecorder.addEventListener("stop", async () => {
          recordedAudioBlob = new Blob(recordedChunks, { type: mediaRecorder.mimeType || "audio/webm" });
          recordedAudio.src = URL.createObjectURL(recordedAudioBlob);
          recordedAudio.hidden = false;
          recordingStatus.textContent = "Kayıt hazır. Analiz Et butonuna basabilirsin.";
          stream.getTracks().forEach((track) => track.stop());
          await saveCurrentRecording(recordedAudioBlob);
        });

        mediaRecorder.start();
        startRecordingButton.disabled = true;
        stopRecordingButton.disabled = false;
        recordingStatus.textContent = "Kayıt alınıyor...";
      } catch (error) {
        recordingStatus.textContent = "Mikrofon hatası: " + error;
      }
    });

    stopRecordingButton.addEventListener("click", () => {
      if (mediaRecorder && mediaRecorder.state !== "inactive") {
        mediaRecorder.stop();
      }
      startRecordingButton.disabled = false;
      stopRecordingButton.disabled = true;
    });

    audioFile.addEventListener("change", () => {
      if (audioFile.files[0]) {
        recordedAudioBlob = null;
        recordedChunks = [];
        recordedAudio.hidden = true;
        recordingStatus.textContent = "Dosya seçildi. Analiz için seçilen dosya kullanılacak.";
      }
    });

    saveFileRecordingButton.addEventListener("click", async () => {
      const selectedAudioFile = audioFile.files[0];
      if (!selectedAudioFile) {
        messageEl.textContent = "Lütfen önce ses dosyası seç.";
        return;
      }
      await saveCurrentRecording(selectedAudioFile);
    });

    async function analyzeSession() {
      analyzeButton.disabled = true;
      saveFileRecordingButton.disabled = true;
      startRecordingButton.disabled = true;
      analysisProgress.hidden = false;
      analysisProgress.max = sessionResults.length;
      analysisProgress.value = 0;

      for (let index = 0; index < sessionResults.length; index++) {
        const row = sessionResults[index];
        messageEl.textContent = `${index + 1}/${sessionResults.length} analiz ediliyor`;
        analysisProgress.value = index;

        const formData = new FormData();
        formData.append("audio_file", row.audio_blob, `sentence_${index + 1}.webm`);
        formData.append("correct_text", row.shown_sentence);

        const response = await fetch("/analyze-reading", { method: "POST", body: formData });
        const payload = await response.json();
        if (!response.ok) {
          row.stt_text = "";
          row.predicted_error_label = "analiz_hatasi";
          row.exercise_recommendation = { error: payload };
          continue;
        }

        row.stt_text = payload.stt_text || "";
        row.predicted_error_label = payload.predicted_error_label || "";
        row.exercise_recommendation = payload.exercise_recommendation || {};
      }

      analysisProgress.value = sessionResults.length;
      messageEl.textContent = "Analiz tamamlandı. Genel analiz hazır.";
      showSummary();
    }

    document.getElementById("newSentence").addEventListener("click", getSentence);
    analyzeButton.addEventListener("click", analyzeSession);
    /*
    document.getElementById("analyze").addEventListener("click", async () => {
      const selectedAudioFile = audioFile.files[0];
      if (!currentSentence || (!recordedAudioBlob && !selectedAudioFile)) {
        messageEl.textContent = "Lütfen cümle ve ses dosyasını hazırla.";
        return;
      }
      messageEl.textContent = "Analiz ediliyor...";
      const formData = new FormData();
      if (recordedAudioBlob) {
        formData.append("audio_file", recordedAudioBlob, "microphone_recording.webm");
      } else {
        formData.append("audio_file", selectedAudioFile);
      }
      formData.append("correct_text", currentSentence.sentence);
      const response = await fetch("/analyze-reading", { method: "POST", body: formData });
      const payload = await response.json();
      if (!response.ok) {
        messageEl.textContent = JSON.stringify(payload, null, 2);
        return;
      }
      sessionResults.push({
        sentence_id: currentSentence.id,
        shown_sentence: currentSentence.sentence,
        stt_text: payload.stt_text || "",
        predicted_error_label: payload.predicted_error_label || "",
        sub_type: currentSentence.sub_type,
        exercise_recommendation: payload.exercise_recommendation || {},
      });
      updateProgress();
      if (sessionResults.length >= limit) {
        messageEl.textContent = "Kayıt tamamlandı. Genel analiz hazır.";
        showSummary();
      } else {
        messageEl.textContent = "Kayıt tamamlandı. Sonraki cümleye geç.";
        await getSentence();
      }
    });
    */
    updateProgress();
    getSentence();
  </script>
</body>
</html>
"""


@app.get("/analyze-reading")
def analyze_reading_info():
    return {
        "message": "Bu endpoint POST multipart/form-data ile calisir.",
        "required_fields": ["audio_file", "correct_text"],
    }


@app.post("/analyze-reading")
async def analyze_reading(
    audio_file: UploadFile = File(...),
    correct_text: str = Form(...),
):
    if not correct_text.strip():
        raise HTTPException(status_code=400, detail="correct_text bos olamaz.")

    suffix = Path(audio_file.filename or "").suffix or ".wav"

    try:
        audio_bytes = await audio_file.read()
        if not audio_bytes:
            raise HTTPException(status_code=400, detail="audio_file bos olamaz.")

        with tempfile.NamedTemporaryFile(delete=False, suffix=suffix) as temp_audio:
            temp_audio.write(audio_bytes)
            temp_audio_path = Path(temp_audio.name)

        try:
            stt_text = transcribe_optimized(temp_audio_path)
        finally:
            temp_audio_path.unlink(missing_ok=True)

        predicted_error_label = detect_error_label(correct_text, stt_text)
        exercise_recommendation = recommend_exercise(predicted_error_label)

        return {
            "stt_text": stt_text,
            "predicted_error_label": predicted_error_label,
            "exercise_recommendation": exercise_recommendation,
        }
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(
            status_code=500,
            detail=f"Okuma analizi sirasinda hata olustu: {exc}",
        ) from exc


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(
        "scripts.end_to_end_demo:app",
        host="0.0.0.0",
        port=8000,
        reload=False,
    )
