# Disleksi Okuma Analizi

A reading-analysis system for children with dyslexia: the child reads a sentence
aloud, the system transcribes it, compares it against the expected text, classifies
the reading error, and recommends an exercise.

`Python` · `FastAPI` · `Whisper` · `Google STT` · `wav2vec2` · `Flutter` · `Dart` · **5 STT models compared** · **466 recordings** · **5 error classes** · **0.152 CER**

> **Not a medical device.** Research and coursework prototype. It does not diagnose
> dyslexia and is not a substitute for a speech-language therapist.

## The problem

Dyslexia affects roughly 1 in 10 children, and the reading errors it produces are
specific: letters substituted (b↔d, p↔b), letters dropped, letters added, letters
transposed within a word, whole words swapped for similar ones. A therapist
catalogues those errors by ear, session after session.

This project asks whether that cataloguing can be automated well enough to be
useful between sessions — and which speech-to-text engine is good enough to build on.

## The result that decided the stack

466 recordings from three readers, five STT engines, scored on word and character
error rate against the reference text:

| Engine | WER | CER | Exact match |
|---|---|---|---|
| **whisper-medium** | **0.290** | **0.152** | 0.468 |
| google-stt | 0.296 | 0.178 | **0.496** |
| whisper-small | 0.360 | 0.169 | 0.378 |
| wav2vec2-xls-r-turkish | 0.428 | 0.171 | 0.227 |
| whisper-base | 0.458 | 0.200 | 0.240 |

Whisper-medium wins on WER and CER; Google STT wins on exact match. That split is
the interesting part: exact match rewards getting short sentences perfectly right,
while CER rewards getting close on the hard ones. For error *classification* what
matters is the character-level alignment, so the pipeline uses whisper-medium.

`data/model_summary.csv` holds the full table; `scripts/compare_stt_models.py`
regenerates it.

## How the error detection works

Not a classifier — a string alignment. Levenshtein operations between the reference
and the transcript are mapped to reading-error categories:

| Operation | Label |
|---|---|
| substitute, and the pair is a soft/hard consonant (p↔b, t↔d, k↔g, s↔z) | `harf_degistirme` |
| substitute, other | `harf_degistirme` |
| delete | `harf_atlama` |
| insert | `harf_ekleme` |
| transposition within a word | `harf_yer_degistirme` |
| whole-word substitution | `kelime_degistirme` |
| no operation | `okuma_dogru` |

I chose alignment over a trained classifier deliberately: the output has to be
explainable to a parent. "You read *kipat* instead of *kitap*, that is a letter
transposition" is a sentence a parent can act on. A probability is not.

`scripts/detect_error_label.py` is the whole thing, around 300 lines.

## Architecture

```
┌──────────────┐   audio   ┌─────────────────┐   transcript   ┌──────────────┐
│ Flutter app  │ ────────► │ FastAPI backend │ ─────────────► │  alignment   │
│  (recording) │           │  whisper-medium │                │  → label     │
└──────────────┘ ◄──────── └─────────────────┘ ◄───────────── └──────────────┘
      │                            │
      │                            └─► exercise recommender
      └─ reading_sentences.json (offline, ships with the app)
```

The mobile app works offline for reading sentences and only needs the backend for
analysis, so a dropped connection does not stop a session.

```
scripts/
├── detect_error_label.py        alignment → error label (the core)
├── exercise_recommender.py      label → suggested exercise
├── end_to_end_demo.py           FastAPI: POST /analyze-reading
├── run_whisper_medium_optimized.py   STT with denoising
├── run_google_stt.py            Google STT baseline
├── compare_stt_models.py        the WER/CER table above
└── predict_error_labels.py      batch labelling over a CSV
mobile_app/                      Flutter app (lib/main.dart, 197 KB)
data/                            scored results, sentence lists, pair tables
models/                          (not committed — weights are downloaded)
```

## Data

**No audio is in this repository.** The recordings are speech from three
participants, which is health-adjacent personal data; shipping them in a public repo
would be wrong regardless of consent.

What is committed:

- **sentence lists** — the reading material, no personal content
- **pair tables** — `audio_wav/r1/...`, `audio_wav/r2/...` paths with the reference
  text and the error label. Participants appear only as `r1`, `r2`, `r3`.
- **all model outputs** — every transcript for every engine, so the comparison can
  be checked without re-running inference

That means the WER/CER numbers above are reproducible from what is here, but the
pipeline cannot be re-run end to end without the audio.

**Dataset note.** The recordings were collected for this project. Labels were
assigned by the reader who collected them, not by a clinician, which is the main
methodological weakness — see below.

## Environment

- **Python 3.11**, pinned in `.python-version` and `runtime.txt`
- `fastapi`, `uvicorn`, `python-multipart`, `numpy`, `openai-whisper`, `imageio-ffmpeg`
- **Flutter 3.3+ / Dart** for the mobile app
- Whisper weights are **not** committed (1.4 GB for medium); `openai-whisper`
  downloads them on first use into `models/whisper/`

Deployment config for Render is in `render.yaml`.

## What I would do differently

**Labels from a clinician, not from us.** The five error classes are the right
ones — they match the reading-error literature — but the annotations were made by
the people who collected the data. An inter-annotator agreement figure would be the
first thing a reviewer asks for and it does not exist here.

**The sample is three readers.** 466 recordings sounds like a lot until you notice
it is three people with different severity. The classifier-free approach helps — no
training means no overfitting to three speakers — but a claim about dyslexic readers
in general cannot be made from this.

**Per-reader calibration is missing.** A reader who consistently drops final
consonants is showing a habit, not an error. The alignment treats every deviation
as an error, which inflates the count for readers with a persistent pattern.

**Whisper's errors and the child's errors are mixed together.** If the model
mishears a correctly-read word, the alignment reports a reading error that did not
happen. Separating STT error from reader error would need a confidence threshold or
a second engine as a tiebreak — the data for that is already collected, the logic is
not written.

## Licence

MIT for the code — see [LICENSE](LICENSE). The reading sentences and exercise texts
are original to this project.
