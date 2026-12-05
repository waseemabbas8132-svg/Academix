# Academix Tomorrow AI Demo Report

**Checked:** 30 November 2026  
**Scope:** Existing assignment workflow, local inference safety, service readiness, and demo data.

## Executive result

**A real handwritten assignment was not evaluated in this run.** Physical
memory readings during the follow-up were **5.05–5.35 GiB available**, below
the hardcoded 8 GiB guard. TrOCR/Ollama preflight blocked model loading;
neither model was loaded and no OCR or grading request was sent. The available
handwritten-looking demo PNGs are explicitly labeled synthetic fixtures, not a
student's uploaded work.

The user has since supplied a 12-page scanned DAA assignment. Its PDF routing
was fixed and all 12 pages were prepared as OCR inputs without loading TrOCR.
The latest preflight still measured only **5.18 GiB**, so no real OCR or
grading was run.

The application and its existing teacher/student workflow are usable. The
backend is connected to PostgreSQL, the migration is current, the API and
Flutter web build were verified, and both demo roles authenticated. The
currently published 24/30 result is the existing manually prepared synthetic
demo sample—not a live AI result.

## Inspected

- TrOCR loading, image preprocessing, line segmentation, PDF/DOCX extraction,
  page metadata, and OCR uncertainty handling.
- Qwen/Ollama prompt, native JSON schema, evidence checks, score bounds, and
  question segmentation.
- Assignment/rubric/question models, evaluation jobs, worker snapshots,
  extraction persistence, teacher review/approval/publication routes, and
  student result gating.
- Flutter's AI evaluation, original-file review, teacher dashboard, and student
  dashboard paths.
- Existing demo guide, model smoke artifact, demo seeder, and sample assets.
- PostgreSQL connection/migration/job status, Ollama model inventory and
  residency, current RAM, and local TrOCR cache.

The existing pipeline already keeps AI marks provisional, requires teacher
approval and explicit publication, and prevents students from seeing
unpublished results. This run did not change those rules.

## Fixed

- Added a fail-closed **8 GiB available-physical-memory** check before TrOCR
  loads and before Ollama grading starts. If memory cannot be measured or is
  below the threshold, model loading is blocked with an explicit error.
- Made the evaluation worker process only one inference job at a time.
- Release TrOCR's cached model/processor and collect memory after extraction;
  persist extracted segments before Qwen starts. The Qwen evaluator unloads its
  Ollama model after grading.
- Retry invalid JSON or invalid score/evidence output once. If the second
  response is still invalid, return no marks and flag the question for teacher
  review rather than failing open.
- Offset page numbers across multiple uploaded images/documents so extracted
  segments retain submission order and page references.
- Detect DOCX-embedded images and flag the original for review instead of
  silently treating embedded handwriting as extracted text.
- Inspect PDF text quality and image coverage per page; ignore scanner
  watermarks/metadata as meaningful text, route scan-backed pages to OCR, and
  retain page numbers. Empty and unreadable pages now receive explicit review
  warnings.
- Added focused tests for memory blocking, model lifecycle order, bounded retry,
  multiple-image page numbering, format routing, and early extraction
  persistence.

## REAL MODEL INFERENCE

| Model | Current-run result |
|---|---|
| `microsoft/trocr-base-handwritten` | **Not loaded; no OCR inference.** Its local cache and a 1,333,384,464-byte model weight file were found. The 8 GiB guard blocked loading. |
| `qwen2.5:3b` via Ollama | **Installed, not loaded; no grading inference.** `ollama list` found the model and `ollama ps` showed no resident model. At current headroom, the guard blocks a request before it reaches Ollama. |

No model response, OCR text, question marks, AI feedback, total, or percentage
was generated for a real submission in this run.

A repository artifact at
[`production_smoke.json`](./ai-engine/evaluation/results/final_ai_sprint_20261117/production_smoke.json)
records a prior actual Qwen response to a **synthetic typed** photosynthesis
answer (`q1`, 3/5). It is historical evaluator-only evidence—not a handwritten
OCR test, a current inference, a persisted assignment result, or a human
accuracy measurement.

## Low-memory recovery investigation

### What the 8 GiB threshold means

- `MINIMUM_FREE_MEMORY_BYTES = 8 * 1024**3` in
  [`resource_guard.py`](./ai-engine/academix_ai/resource_guard.py) is a
  **hardcoded, fail-closed safety limit**.
- It is **not an empirically measured minimum** for either model. The earlier
  demo notes describe 8 GiB as a conservative operational target and explicitly
  say it is not a benchmark.
- The code has no dynamic OCR peak-memory estimate, Qwen/Ollama peak-memory
  estimate, or per-model budget calculation. The check compares current
  available physical memory with the fixed threshold.
- Therefore, 8 GiB is conservative rather than a proven requirement, but the
  current evidence is not enough to lower it safely.

### Critical scanned-PDF routing fix

The supplied
[`243742_DAA_Assignment.pdf`](./test-data/243742_DAA_Assignment.pdf) has 12
pages. Every page's extractable PDF text is only `CamScanner`, while each page
contains scanned image content. Previously, any non-empty text layer short-
circuit skipped OCR and would have retained only that watermark.

The PDF extractor now filters known scanner/page metadata, checks printable
text quality, and considers the amount of text relative to page image coverage.
Meaningful digital text is extracted page-wise; pages without meaningful text
but with images/graphics are sent to the existing OCR path. This avoids
duplicating PDF text and OCR output on the same page. Digital and scanned pages
in a mixed PDF are routed independently. Blank pages and pages with no readable
OCR text receive explicit warnings and review flags.

The exact DAA PDF was classified without model inference. **Pages 1–12 are
queued for TrOCR** and rendered one at a time at 2× resolution to
[`243742_DAA_Assignment_ocr_pages/`](./test-data/243742_DAA_Assignment_ocr_pages/);
the page-number/image mapping is recorded in
[`ocr_queue.json`](./test-data/243742_DAA_Assignment_ocr_pages/ocr_queue.json).
The original PDF is unchanged. The manifest records 5.07 GiB available during
image preparation; the subsequent actual TrOCR preflight measured 5.18 GiB
against the unchanged 8 GiB threshold and blocked loading. No handwriting,
equations, or symbols have been transcribed or assessed.

Files changed for this routing fix: [text_extractor.py](./ai-engine/preprocessing/text_extractor.py),
[test_pipeline.py](./ai-engine/tests/test_pipeline.py), this report, and
[`ACADEMIX_REAL_DAA_OCR_TEST.md`](./ACADEMIX_REAL_DAA_OCR_TEST.md). The
page-render PNGs and queue manifest are prepared inputs, not OCR output.

### Current machine evidence

| Measurement | Follow-up observation |
|---|---|
| Total physical memory | 15.69 GiB |
| Available physical memory | 5.35 GiB, 5.13 GiB, 5.05 GiB after a metadata-only PyTorch import, 5.21 GiB on the previous guard preflight, and 5.18 GiB on the latest DAA OCR preflight |
| Available virtual memory / free pagefile | 14.59 GiB / 11.19 GiB; this is not a substitute for free physical RAM |
| Ollama | `qwen2.5:3b` is installed; `ollama ps` shows no loaded model |
| Ollama server process | About 0.03 GiB working set / 0.05 GiB private memory; no model runner was resident |
| Python/PyTorch process | No active inference process found. A separate metadata-only PyTorch `2.15.0+cpu` import used 0.190 GiB working set (0.190 GiB peak for that short-lived process); this did not load model weights and is not an inference-memory estimate. `torch.version.cuda` is `None`, CUDA unavailable, and configured thread count is 4 |

The largest observed working sets included VS Code processes (0.81 and 0.57
GiB), Windows memory compression (0.56 GiB), Chrome (0.51 GiB), and Windows
Defender (0.50 GiB). No unrelated processes were stopped.

### Model/runtime sizing and sequential-workload options

- TrOCR's cached weight file is **1,333,384,464 bytes** (about 1.24 GiB as
  float32 weights). This is a file/weight size, **not** a measured peak during
  model loading or inference.
- The cached TrOCR processor is configured to resize to **384 × 384**. The
  existing preprocessing caps the source image at 2400 pixels, segments
  handwriting into lines, and calls the recognizer serially with one image
  crop per call (batch size 1). The model and tensors remain on CPU by default.
  Further shrinking the source risks losing handwriting detail and would not
  reduce the processor's configured model input below 384 × 384.
- Ollama reports the quantized `qwen2.5:3b` model as 1.9 GB; a prior local API
  observation recorded a 2,420,574,780-byte model size. Neither value measures
  actual resident or peak RAM. The evaluator uses CPU (`num_gpu: 0`), four
  threads, and an 8192-token context.
- The code already supports one page/line at a time, batch size 1, CPU
  inference, a single evaluation job at a time, TrOCR cleanup before Qwen,
  persistence of extracted text before grading, and an Ollama unload request
  after grading. The available 5.05 GiB is still below the current guard, and
  no peak-memory measurement exists to prove that loading either model alone
  is safe at this headroom.

### Decision and actual outcome

**No model was loaded and no inference was attempted.** The user-supplied DAA
PDF is now available as a real handwritten test input, but the 8 GiB guard
blocks TrOCR at the latest 5.18 GiB reading. There is consequently no genuine
OCR text, Qwen evaluation, marks, feedback, total, percentage, or new teacher
approval/publication result to report.

**Next safe action:** have the presenter close applications they choose to
close, without terminating processes programmatically, until the preflight
reports at least 8 GiB available; then run the queued DAA pages through TrOCR
sequentially and verify the extracted text against the original. Do not start
Qwen grading until the assignment questions and teacher rubric have been
confirmed. If the machine cannot reach the guard threshold, use a machine with
sufficient free RAM rather than lowering the guard based only on model file
sizes.

## REAL handwritten assignment result

**No AI result is available.** The two demo PNG examples visibly state
“SYNTHETIC CLASSWORK SAMPLE” and “NOT AN UPLOADED SUBMISSION”; the prepared
DOCX is likewise documented as synthetic. The user-supplied DAA PDF is real
handwritten test input, but TrOCR was blocked before inference. No synthetic
fixture was passed off as real OCR or student work.

| Required result | Actual result |
|---|---|
| Extracted OCR text | None; TrOCR did not run. |
| Question-wise AI marks/maxima | None; Qwen did not run. |
| AI feedback/reasoning | None for a live assignment. |
| Total/percentage | None for a live assignment. |
| Real handwritten end-to-end evaluation | **Not completed.** |

### Existing synthetic published sample (not AI-generated)

The prepared demo sample is recorded as **9/10, 8/10, 7/10 = 24/30
(80.0%)**. Its feedback is teacher/demo-authored:

- **q1:** Good explanation of solar heating and the change from liquid water
  to vapor.
- **q2:** Correctly distinguishes condensation from precipitation and gives
  rain as an example.
- **q3:** Identifies collection and runoff; add more detail about how water
  returns to the oceans.

This is the existing published demo fixture documented in
[`ACADEMIX_TODAY_LIVE_DEMO_GUIDE.md`](./docs/ACADEMIX_TODAY_LIVE_DEMO_GUIDE.md).
It is **not** OCR output, Qwen feedback, or a real student's AI grade.

## AUTOMATED TESTS

- AI-engine full test suite: **151 passed**.
- Focused suites (`test_pipeline.py` and `test_evaluation_quality.py`): **57
  passed**. They include controlled PDF/DOCX fixtures and mocked OCR, proving
  routing and page-metadata behavior but not model-backed OCR accuracy.
- Full backend test suite: **76 passed** (two existing dependency deprecation
  warnings). This includes synthetic teacher review, approval/publication, and
  student visibility cases.
- Flutter static analysis: **passed, no issues found**.
- Flutter web production build: **passed**.
- Flutter full test suite: **37 passed, 1 failed**. The failure is the existing
  124-pixel narrow-width dashboard overflow in
  `professional_workflows_test.dart`; it is unrelated to these AI changes and
  was not modified. A fixture test also printed a non-fatal off-screen tap
  warning.

### Formats exercised by automated tests

| Format | Test evidence | Real model-backed test? |
|---|---|---|
| JPG/JPEG/PNG | File-extension routes tested with generated images and a stub recognizer. | No. |
| Digital PDF | Generated multi-page PDF text and page preservation tested. | No OCR required. |
| Scanned PDF | Generated pages tested with a stub recognizer and low-confidence handling. | No. |
| DOCX | Generated paragraph/table extraction tested; embedded-image warning tested. | No. |
| Legacy DOC | Explicit rejection tested. | Not supported. |

No format was tested end-to-end with a real uploaded student document and both
production models.

## MANUAL VERIFICATION

- PostgreSQL was reachable; configured dialect is PostgreSQL. Alembic reported
  revision `20261117_manual_reviews` at head.
- Read-only job-status query found one completed job and **no pending or
  processing jobs** before the API was started.
- FastAPI health endpoint returned `ok`; local web server returned HTTP 200.
- Fresh login requests for both existing demo roles succeeded, and both
  role-specific dashboards returned successfully. The teacher dashboard
  currently reports **0 pending AI evaluations** and **1 released grade**.
- The browser rendered the existing student assignment/result screen and
  showed the published **24/30 synthetic sample**.
- No new review edits, approval, or publication were performed for this run.
  Their behavior is covered by the backend tests above; the existing sample
  was already published.
- `ollama ps` showed no resident model. No evaluation request was submitted.

## RAM and remaining limitations

- Total visible RAM was about **15.69 GiB**; follow-up readings ranged from
  **5.05 to 5.35 GiB available**; the latest DAA preflight was **5.18 GiB**.
  A metadata-only PyTorch process peaked at **0.190 GiB**; this does not
  measure TrOCR model loading or inference. The 8 GiB guard is conservative
  and hardcoded, not a measured model minimum.
- No process was killed and no guard/configuration override was used.
- The user-supplied DAA PDF is prepared for OCR but has not been processed by
  TrOCR. The result currently visible to the student remains the synthetic,
  manually prepared sample.
- The teacher dashboard has no pending live AI evaluation to demonstrate.
- DOCX-embedded images are warned for teacher review and are not OCR-processed.
  Legacy `.doc` remains unsupported.
- The local Flutter test suite has the unrelated narrow-width overflow noted
  above.

## Tomorrow startup and safe-demo commands

Use the existing project environment and database; do not reset records or run
migrations as part of the demo. Check the headroom before requesting an AI
evaluation:

```powershell
# Preflight (must report at least 8 GiB free before any AI job)
$os = Get-CimInstance Win32_OperatingSystem
$freeGiB = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
"Available RAM: $freeGiB GiB"
ollama list
ollama ps
Get-NetTCPConnection -LocalPort 5432,8000,11434 -State Listen -ErrorAction SilentlyContinue
```

PostgreSQL and Ollama were already listening during this verification. Keep
using those existing services; do not start duplicate instances. The PostgreSQL
listener did not map to a Windows service record, so its service-start command
could not be safely identified here.

**Terminal 1 — FastAPI** (from the backend directory):

```powershell
Set-Location C:\Users\SUNNY.COMPUTERS\academix\backend
.\venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000
```

**Terminal 2 — Flutter web** (serve the verified build):

```powershell
Set-Location C:\Users\SUNNY.COMPUTERS\academix
python -m http.server 5173 --bind 127.0.0.1 --directory build\web
```

If the frontend needs rebuilding:

```powershell
Set-Location C:\Users\SUNNY.COMPUTERS\academix
flutter build web --no-pub --no-web-resources-cdn --no-wasm-dry-run
```

Open `http://127.0.0.1:5173/`; API health is at
`http://127.0.0.1:8000/api/v1/health`. Sign in with the existing teacher and
student demo accounts; credentials are intentionally not repeated in this
report. Before requesting any evaluation, confirm the 8 GiB preflight and use
one submission at a time. Review OCR against the original, edit as needed, and
publish only after explicit teacher approval.

## Verification labels

- **REAL MODEL INFERENCE:** None in this run.
- **AUTOMATED TESTS:** Reported separately above; backend/AI tests use synthetic
  inputs and stubs where indicated.
- **SYNTHETIC TESTS/SAMPLE:** Existing 24/30 published demo fixture and
  generated format-test documents; never live AI output.
- **MANUAL VERIFICATION:** Service health, database/migration, role login,
  dashboards, and the existing student-visible published fixture.
- **UNVERIFIED FUNCTIONALITY:** TrOCR/Qwen inference on genuine handwriting,
  live question-wise grading, and a new teacher approval/publication cycle.
