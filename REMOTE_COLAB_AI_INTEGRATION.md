# Remote Colab AI Grading Integration

## Status and safety

The remote integration is implemented but has **not** been verified against a
running Google Colab worker. Contract and backend behavior are covered by local
tests with mocked remote responses. Do not describe remote inference as
operational until the authenticated health and evaluation checks have completed
against the actual worker.

Remote grading is disabled by default. When enabled, only a fully validated,
question-complete result with non-empty extracted text and evidence-grounded
answers is automatically released. Any failed request or unscorable result
leaves the submission intact and either marks its persisted evaluation job
failed or records a completed result requiring teacher review.

## Architecture

1. FastAPI stores the original submission files and submission row using its
   existing validated upload storage.
2. With `REMOTE_AI_ENABLED=true`, the same database transaction creates a
   persisted `EvaluationJob`. After commit, the existing background job
   executor starts processing; the student submission request does not wait on
   a fragile Colab connection.
3. The backend reads the retained original files, loads the current assignment
   instructions and teacher rubric, and sends a multipart request to the
   remote worker. The request uses HTTPS, a server-only bearer token, a timeout,
   and the durable evaluation job ID as its idempotency key.
4. The worker applies the existing extraction and evaluation pipeline.
   TrOCR selects CUDA when PyTorch reports it available; Ollama is left to
   select available GPU layers on the worker. The local backend's existing
   CPU-only Ollama default is unchanged.
5. Backend validation checks submission and assignment identity, schema
   version, exact rubric-question coverage, maxima, finite bounded marks,
   evidence, total arithmetic, and assignment maximum.
6. On a publishable result, the backend writes extracted segments, evaluation
   data, the release audit, and the final submission grade in one transaction.
   The submission row is locked and already-graded work is never overwritten.
7. When a result is incomplete or needs review, the AI evaluation remains
   pending and no official grade is written. Worker/network/schema errors mark
   the job failed; the saved original submission is retained.

The current job state machine uses `pending`, `processing`, `completed`, and
`failed`. A completed but unpublishable AI response is recorded as a pending
teacher evaluation plus an `EvaluationFeedback` audit item with
`kind=remote_ai_auto_release` and `release_status=needs_review`. Successful
automatic releases use `release_status=released`, `approved_by=remote-ai-worker`,
and the approved/released marks on the existing evaluation and submission
records.

## Environment variables

Configure these only in the backend process environment or its private
`backend/.env`; never put the token in Flutter configuration:

| Variable | Required | Meaning |
|---|---:|---|
| `REMOTE_AI_ENABLED` | Yes | Enable remote evaluation and automatic release; defaults to `false` |
| `REMOTE_AI_BASE_URL` | Yes when enabled | HTTPS worker base URL, e.g. `https://worker.example.net`; HTTP is allowed only on loopback for local testing |
| `REMOTE_AI_API_TOKEN` | Yes when enabled | Shared bearer token, minimum 32 characters; keep private |
| `REMOTE_AI_TIMEOUT_SECONDS` | Yes when enabled | Per-attempt request timeout; defaults to 180 seconds |

The backend retries transport errors and 5xx responses up to two additional
times with the same idempotency key. The configured timeout applies to each
attempt, so worst-case time can exceed one timeout interval. Retries do not
cause duplicate publication: processing jobs are claimed once, each job has
one evaluation record, and grade publication is guarded by a database row lock
and already-graded check.

The worker also reads:

- `REMOTE_AI_API_TOKEN` — same secret as the backend
- `REMOTE_AI_GRADING_MODEL` — defaults to `qwen2.5:3b`
- `AI_OLLAMA_BASE_URL` — defaults to loopback `http://127.0.0.1:11434`
- `AI_OCR_MODEL` — defaults to `microsoft/trocr-base-handwritten`
- `AI_PROCESSING_MAX_PAGES` — defaults to 30
- `AI_OCR_LOW_CONFIDENCE_THRESHOLD` — defaults to 0.6
- `REMOTE_AI_MODEL_TIMEOUT_SECONDS` — defaults to 240

The worker refuses inference if the existing physical-memory safety guard
detects less than 8 GiB available. Do not disable or bypass this guard.

## API contract

Both worker endpoints require:

```http
Authorization: Bearer <REMOTE_AI_API_TOKEN>
```

### Health

`GET /health`

Returns worker-process liveness and version only. The handler does not load
models or prove that GPU inference is available:

```json
{"status":"ok","worker_version":"1"}
```

### Evaluate

`POST /v1/evaluate`

Headers:

```http
Authorization: Bearer <REMOTE_AI_API_TOKEN>
Idempotency-Key: <persisted Academix evaluation job ID>
```

Content type is multipart form data:

- `metadata`: JSON encoded `RemoteEvaluationRequest`
- `files`: zero or more repeated PDF/PNG/JPEG files

Text-only submissions are supported when `submission_text` is non-empty. Uploads
are limited to PDF, PNG, JPG, or JPEG, at most 10 files and 30 MiB total by the
worker. The backend additionally applies its existing upload type and
per-file-size checks.

Example metadata:

```json
{
  "contract_version": "1",
  "submission_id": "submission-uuid",
  "assignment_id": "assignment-uuid",
  "submission_text": null,
  "assignment_total_marks": "10.00",
  "assignment_instructions": "Answer question 1.",
  "teacher_instructions": "Award credit only for the listed criteria.",
  "assignment_model_answer": null,
  "questions": [
    {
      "question_id": "q1",
      "prompt": "Explain the concept.",
      "maximum_marks": "10.00",
      "model_answer": "Teacher-provided reference answer.",
      "acceptable_answers": [],
      "criteria": [],
      "partial_credit_rules": []
    }
  ]
}
```

A valid response contains:

- `submission_id`, `assignment_id`, `contract_version`
- `extracted_text` and source/page/confidence-bearing `segments`
- one result per rubric question, with answer, `marks`, `maximum_marks`,
  confidence, feedback, explanation, evidence, and `needs_review`
- `maximum_marks`, optional `total_marks`, overall feedback, warnings
- `evaluation_status` (`completed` or `needs_review`)
- `schema_validated` and `model_info` (OCR model, grading model, worker version)

For `completed`, every question needs numeric in-range marks, non-empty
question feedback and answer-grounded evidence, `schema_validated=true`, and
the total must equal the sum of question marks. For `needs_review`, total marks
must be null. The backend independently rechecks all release-critical fields
against its own saved rubric and assignment.

The contract implementation is shared in
`ai-engine/academix_ai/remote_contracts.py`.

## Colab setup requirements

- A Colab runtime with a Tesla T4 (or compatible CUDA GPU), sufficient free
  host RAM for the 8 GiB inference guard, and GPU-compatible PyTorch.
- The private Academix `ai-engine` source and its dependencies.
- A local Ollama installation with `qwen2.5:3b` downloaded.
- A verified/local cached `microsoft/trocr-base-handwritten` checkpoint and
  processor. The worker uses local-only model loading.
- A secure HTTPS tunnel from the backend to the Colab worker. Do not publish an
  unauthenticated port or put the token in a notebook cell output.
- Store `REMOTE_AI_API_TOKEN` in Colab Secrets and the backend secret store.
  Generate a fresh random value of at least 32 characters for the deployment.

## Startup commands

### Colab worker

From the Colab environment after placing the repository at `/content/academix`:

```bash
cd /content/academix/ai-engine
python -m pip install -e ".[ocr,worker]"
```

Confirm Colab's PyTorch sees the GPU and the model files are present before
starting:

```bash
python -c "import torch; print('cuda_available=', torch.cuda.is_available()); print('device=', torch.cuda.get_device_name(0) if torch.cuda.is_available() else 'CPU')"
python -c "from transformers import TrOCRProcessor, VisionEncoderDecoderModel; n='microsoft/trocr-base-handwritten'; TrOCRProcessor.from_pretrained(n, local_files_only=True); VisionEncoderDecoderModel.from_pretrained(n, local_files_only=True); print('TrOCR cache ready')"
nvidia-smi
```

If Colab's preinstalled PyTorch was replaced with a CPU-only build, restore a
CUDA-compatible PyTorch build for that runtime before continuing. Do not claim
GPU inference based only on the allocated hardware; verify both
`torch.cuda.is_available()` and Ollama's loaded-model GPU allocation.

Set secrets without printing their values:

```python
import os
from google.colab import userdata
os.environ["REMOTE_AI_API_TOKEN"] = userdata.get("REMOTE_AI_API_TOKEN")
os.environ["AI_OLLAMA_BASE_URL"] = "http://127.0.0.1:11434"
os.environ["REMOTE_AI_GRADING_MODEL"] = "qwen2.5:3b"
```

In a persistent Colab terminal, install/start Ollama and download the model:

```bash
curl -fsSL https://ollama.com/install.sh | sh
ollama pull qwen2.5:3b
OLLAMA_HOST=127.0.0.1:11434 ollama serve
```

In another terminal, confirm the Ollama model and start the authenticated API:

```bash
ollama list
cd /content/academix/ai-engine
python -m uvicorn academix_ai.remote_worker:app --host 0.0.0.0 --port 8081
```

Expose port 8081 only through a TLS tunnel configured for the backend. The
worker still requires its bearer token on `/health` and `/v1/evaluate`.

### Academix backend

In `backend/.env`, set the four `REMOTE_AI_*` values and ensure the existing
`DATABASE_URL`, `SECRET_KEY`, and upload storage settings are configured. Then:

```powershell
cd C:\Users\SUNNY.COMPUTERS\academix\backend
..\.venv\Scripts\python.exe -m alembic upgrade head
..\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000 --reload
```

No schema migration is required for this integration; it uses the existing
evaluation-job, AI-evaluation, extracted-answer, question-evaluation, and
feedback tables.

### Flutter Web

```powershell
cd C:\Users\SUNNY.COMPUTERS\academix
flutter run -d chrome
```

Flutter never receives the remote worker token.

## Testing

Run the integration tests from `backend/`:

```powershell
..\.venv\Scripts\python.exe -m pytest -q tests\test_remote_ai.py
```

The tests cover authenticated health, successful contract calls, timeout
retries, invalid JSON, empty OCR, out-of-range marks, wrong submission
association, worker request deduplication, automatic publication, safe
needs-review behavior, and post-commit enqueueing. They use mocked worker
responses and do not modify real student grades.

Run the full backend suite:

```powershell
..\.venv\Scripts\python.exe -m pytest -q
```

The AI engine suite is:

```powershell
cd ..\ai-engine
..\.venv\Scripts\python.exe -m pytest -q
```

For an actual Colab smoke test, first call authenticated `GET /health`, then
submit a dedicated synthetic or instructor-owned test submission and verify the
backend job, extracted text, evaluation audit, and released status. Do not use
real student work for experimental scoring. Confirm model allocation using
`nvidia-smi`/`ollama ps`. A successful health response alone does not verify
inference.

## Known limitations

- No live Colab worker was available during implementation; remote inference
  and T4 execution remain **unverified**.
- Colab runtimes and tunnel URLs are ephemeral. Update the backend base URL
  when the tunnel changes; failed jobs retain submissions and can be retried
  through the existing teacher evaluation retry workflow.
- Worker idempotency response caching is in-process and bounded to 500 recent
  keys. It is lost on worker restart; durable duplicate-grade prevention is
  enforced by Academix's PostgreSQL job and submission checks.
- Retry timeout is per HTTP attempt, not a single overall wall-clock deadline.
- The OCR model has not been fine-tuned here, and this integration does not
  claim OCR accuracy or AI grading accuracy.
- Automatic release requires all result validation gates. Low-confidence OCR,
  ambiguous question mapping, missing text, missing rubric answers/evidence,
  invalid model output, or any mismatch must remain ungraded for teacher review.
