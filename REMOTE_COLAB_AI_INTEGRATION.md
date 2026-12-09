# Remote Colab AI Grading Integration

## Status and safety

The remote integration is implemented but has **not** been verified against a
running Google Colab worker. Contract and backend behavior are covered by local
tests with mocked remote responses. Do not describe remote inference as
operational until the authenticated health and evaluation checks have completed
against the actual worker.

The checked-in Colab runbook is
[notebooks/Academix_Remote_AI_Colab.ipynb](./notebooks/Academix_Remote_AI_Colab.ipynb).
It installs the existing AI engine, caches and warms the configured TrOCR model,
starts Ollama and the existing authenticated worker, and opens an HTTPS tunnel.
It has not been run against a live Colab runtime in this session.

On the 2026-12-06 acceptance attempt, Colab was reachable but showed **Sign
in**; no authenticated runtime or Colab Secrets were available. The local
backend configuration still had remote AI disabled and no worker URL/token,
and port 8000 was not listening. No live health check, inference, or grade
workflow was performed, and no existing data or grades were changed.

At the final local verification, `REMOTE_AI_ENABLED` was false and neither a
worker URL nor token was configured. A live evaluation request used the local
path and stopped before inference because 1.21 GiB was available against the
8 GiB TrOCR safety requirement. No OCR or grading result was produced.

Remote grading is disabled by default. When enabled, a fully validated result
is stored as a provisional assessment and remains pending teacher review. AI
inference never publishes an official student grade. A teacher must explicitly
approve the assessment and publish the final grade through the existing review
workflow. Any failed request or unscorable result leaves the submission intact
and either marks its persisted evaluation job failed or records a result
requiring teacher review.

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
   select available GPU layers on the worker. The serialized remote worker
   retains loaded models between jobs; the local backend's existing resource
   release behavior is unchanged. Resource errors return an unavailable
   response without generating marks.
5. Backend validation checks submission and assignment identity, schema
   version, exact rubric-question coverage, maxima, finite bounded marks,
   evidence, total arithmetic, and assignment maximum.
6. On a valid result, the backend writes extracted segments, provisional
   question marks, feedback, and an audit record in one transaction. The
   evaluation remains pending; no official submission marks or grade status
   are written by inference.
7. A teacher separately approves or edits the marks and publishes the grade.
   When a result is incomplete or needs review, it remains pending for teacher
   review. Worker/network/schema errors mark the job failed; the saved
   original submission is retained.

The current job state machine uses `pending`, `processing`, `completed`, and
`failed`. A completed validated AI response is recorded as a pending teacher
evaluation plus an `EvaluationFeedback` audit item with
`kind=remote_ai_assessment` and `release_status=awaiting_teacher_approval`.
Invalid or incomplete results use `release_status=needs_review`. Neither status
publishes a grade. The teacher approval and publication endpoints are the only
grade-release path for these AI assessments.

## Environment variables

Configure these only in the backend process environment or its private
`backend/.env`; never put the token in Flutter configuration:

| Variable | Required | Meaning |
|---|---:|---|
| `REMOTE_AI_ENABLED` | Yes | Enable remote evaluation; grades still require teacher approval and publication; defaults to `false` |
| `REMOTE_AI_URL` | Yes when enabled | HTTPS worker base URL, e.g. `https://worker.example.net`; HTTP is allowed only on loopback for local testing |
| `REMOTE_AI_TOKEN` | Yes when enabled | Shared bearer token, minimum 32 characters; keep private |
| `REMOTE_AI_TIMEOUT_SECONDS` | Yes when enabled | Per-attempt request timeout; defaults to 180 seconds |

The backend continues to accept the legacy `REMOTE_AI_BASE_URL` and
`REMOTE_AI_API_TOKEN` names as aliases. The worker likewise accepts
`REMOTE_AI_API_TOKEN` as a legacy alias for `REMOTE_AI_TOKEN`. If both a
canonical name and its legacy alias are set, the canonical name takes
precedence. `.env.example` uses the canonical names.

The backend retries transport errors and 5xx responses up to two additional
times with the same idempotency key. The configured timeout applies to each
attempt, so worst-case time can exceed one timeout interval. Processing jobs
are claimed once and each job has one evaluation record. Grade release is
separate and uses the existing teacher-controlled publication checks.

The worker also reads:

- `REMOTE_AI_TOKEN` — same secret as the backend; `REMOTE_AI_API_TOKEN` remains
  an accepted legacy alias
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
Authorization: Bearer <REMOTE_AI_TOKEN>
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
Authorization: Bearer <REMOTE_AI_TOKEN>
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
- The existing Academix `ai-engine` source and its dependencies. The notebook
  accepts a ZIP containing the `ai-engine` folder.
- A local Ollama installation with `qwen2.5:3b` downloaded.
- A verified/local cached `microsoft/trocr-base-handwritten` checkpoint and
  processor. The worker uses local-only model loading.
- A secure HTTPS tunnel from the backend to the Colab worker. Do not publish an
  unauthenticated port or put the token in a notebook cell output.
- Store `REMOTE_AI_TOKEN` and `NGROK_AUTHTOKEN` in Colab Secrets; keep the AI
  token in the backend's private environment.
  Generate a fresh random value of at least 32 characters for the deployment.

## Startup commands

### Colab worker

Use [notebooks/Academix_Remote_AI_Colab.ipynb](./notebooks/Academix_Remote_AI_Colab.ipynb):

1. Open the notebook in Google Colab and select a GPU runtime.
2. Add Colab Secrets `REMOTE_AI_TOKEN` (at least 32 characters) and
   `NGROK_AUTHTOKEN`; grant the notebook access.
3. From the repository root in PowerShell, create an archive of only the
   runtime packages. This excludes datasets, checkpoints, and local caches:

   ```powershell
   $source = @('ai-engine\pyproject.toml', 'ai-engine\academix_ai', 'ai-engine\evaluation', 'ai-engine\inference', 'ai-engine\preprocessing')
   Compress-Archive -Path $source -DestinationPath ai-engine.zip
   ```

4. Run notebook cells in order. It installs `.[ocr,worker]`, downloads the
   configured TrOCR checkpoint into cache, checks the 8 GiB guard, starts
   Ollama with `qwen2.5:3b`, warms the worker's single cached OCR model, and
   starts `academix_ai.remote_worker:app` on port 8000.
5. The notebook opens an HTTPS ngrok tunnel to port 8000 and checks
   authenticated local and public `/health`. Copy the printed base URL into
   the backend environment. The health check confirms liveness only; it does
   not verify OCR or grading inference.

### Academix backend

In `backend/.env`, set the four `REMOTE_AI_*` values and ensure the existing
`DATABASE_URL`, `SECRET_KEY`, and upload storage settings are configured. Use
the same token as the Colab `REMOTE_AI_TOKEN` secret. The backend keeps this
token server-side; never pass it to Flutter. For cold-start and multi-page
documents, a timeout such as 900 seconds may be needed because the configured
timeout applies to each attempt.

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
association, worker request deduplication, no automatic publication, teacher
approval and publication, grade privacy before publication, safe needs-review
behavior, and post-commit enqueueing. They use mocked worker responses and
isolated test data; they do not modify real student grades.

The AI-engine worker endpoint tests can also be run directly:

```powershell
cd ..\ai-engine
..\.venv\Scripts\python.exe -m pytest -q tests\test_remote_worker.py tests\test_pipeline.py
```

These tests verify bearer authentication, multipart file handling,
idempotency, safe resource-error responses, and the worker's model-retention
policy using test doubles. They are not live Colab inference tests.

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

- No live Colab worker was available during final verification; remote
  inference and T4 execution remain **unverified**. FastAPI and PostgreSQL
  were available locally, but the worker URL/token were not configured.
- The notebook has been prepared but not executed against Colab. In particular,
  actual OCR, Qwen evaluation, GPU allocation for Ollama, and the complete
  teacher review workflow remain unverified until a synthetic instructor-owned
  handwritten submission is processed and reviewed.
- Colab runtimes and tunnel URLs are ephemeral. Update the backend base URL
  when the tunnel changes; failed jobs retain submissions and can be retried
  through the existing teacher evaluation retry workflow.
- The remote worker keeps loaded models between serialized requests for
  efficiency. On a recognized memory/model failure it attempts resource
  cleanup and returns an unavailable response; the existing RAM guard remains
  enabled.
- Worker idempotency response caching is in-process and bounded to 500 recent
  keys. It is lost on worker restart; durable duplicate-grade prevention is
  enforced by Academix's PostgreSQL job and submission checks.
- Retry timeout is per HTTP attempt, not a single overall wall-clock deadline.
- The OCR model has not been fine-tuned here, and this integration does not
  claim OCR accuracy or AI grading accuracy.
- Grade release remains teacher-controlled: even a validated AI assessment is
  provisional until an authorized teacher approves and publishes it.
  Low-confidence OCR, ambiguous question mapping, missing text, missing rubric
  answers/evidence, invalid model output, or any mismatch must remain
  ungraded for teacher review.
