# Academix Final Demo Readiness Report

## 1. Architecture inspected

- **Flutter Web:** active app starts at `lib/main.dart`; routing and provider
  setup are in `lib/app/app.dart`. Student and teacher screens are under
  `lib/features/student/` and `lib/features/teacher/`.
- **FastAPI:** backend app/routes/services/models are under `backend/app/`;
  API routes are mounted under `/api/v1`.
- **Database:** PostgreSQL is configured with `DATABASE_URL`; SQLAlchemy models
  and Alembic migrations are in `backend/app/models/` and `backend/migrations/`.
  The live `academix_db` database was reachable on PostgreSQL 18.7, with
  Alembic at `20261117_manual_reviews`.
- **AI engine:** separate Python package under `ai-engine/` contains OCR and
  grading logic. The configured models are
  `microsoft/trocr-base-handwritten` and Qwen 2.5 3B via Ollama.
- **Remote AI:** authenticated Colab worker contract and backend integration
  are documented in `REMOTE_COLAB_AI_INTEGRATION.md`; the Colab runbook is
  `notebooks/Academix_Remote_AI_Colab.ipynb`. Live configuration has remote AI
  disabled, with no worker URL or token configured. The backend accepts
  `REMOTE_AI_URL`/`REMOTE_AI_TOKEN` and the prior
  `REMOTE_AI_BASE_URL`/`REMOTE_AI_API_TOKEN` aliases.

## 2. Feature verification

Status definitions: **Verified working** = directly tested; **Implemented but
not live-tested** = present and covered only by code inspection or isolated
tests; **Not implemented** = no supported implementation; **Blocked by
external dependency** = a required service or resource is unavailable.

| Feature | Status | Evidence |
|---|---|---|
| FastAPI health, login, JWT session | Verified working | Live `/api/v1/health`, teacher/student login, and `/auth/me` returned successfully. |
| Role restrictions | Verified working | Correct-role dashboards returned 200; wrong-role dashboards and student access to private evaluation returned 403. |
| PostgreSQL and migration state | Verified working | Live `academix_db`, PostgreSQL 18.7, Alembic `20261117_manual_reviews`. |
| Local development CORS | Verified working | Browser-origin preflight was accepted for local Flutter origins. |
| Class creation and student join | Verified working | Created an isolated QA class and joined it with the student test account. |
| Assignment, rubric, publish, student visibility | Verified working | Created and published a QA assignment; it appeared in the student's API assignment list and frontend dashboard. |
| Upload, storage, download, preview | Verified working | Uploaded a packaged synthetic handwritten PNG; DB/file persisted, downloaded bytes matched, and image preview returned successfully. |
| Evaluation job persistence and failure safety | Verified working | A live teacher request created a job; the low-memory guard failed it before inference and saved no OCR or marks. |
| Student grade privacy | Verified working | QA submission remained `submitted` with no official marks/feedback; student evaluation access returned 403. |
| Teacher XLSX export | Verified working | Live export was a valid workbook and omitted the unpublished QA submission. |
| Flutter tests and production build | Verified working | 13 Flutter tests passed; web build completed. |
| Mobile dashboard render | Verified working | Fresh app at 390×844 displayed QA class/assignment; no new console or page errors after refresh. |
| Teacher review UI, mark editing, live approval/release | Implemented but not live-tested | Backend workflow is covered by isolated tests, but no valid live assessment was available to review or release. |
| Remote AI config aliases and Colab bootstrap notebook | Implemented but not live-tested | Environment aliases and worker endpoints pass local tests; notebook JSON and Python cells validate. No Colab runtime was available to execute it. |
| Announcements and every secondary screen/button | Implemented but not live-tested | Not exercised end-to-end in this run. |
| Live TrOCR/Qwen or Colab inference | Blocked by external dependency | Remote worker is unconfigured; local evaluation stopped at the 8 GiB safety guard (1.21 GiB available at request time). |
| Registration, password reset, social sign-in, profile editing, persisted notifications | Not implemented | No corresponding backend endpoints; UI reports unsupported actions rather than simulating success. |

## 3. Bugs and limitations discovered

1. **Decimal marks caused a live Flutter runtime error.** FastAPI returns
   `Decimal` marks as strings (for example `"10.00"`), while the Flutter
   assignment model previously cast them directly to `num`. The model now
   accepts numeric strings and preserves fractional values; regression tests
   cover both.
2. **A narrow empty-class dashboard layout was unsafe.** The join button
   inherited the app-wide infinite minimum width. Its local style and the
   dashboard header constraints are now covered by a mobile-width widget test.
3. **Legacy Flutter tests targeted deleted architecture.** They were replaced
   with tests for the active repository, models, privacy, and screens; the full
   suite now passes.
4. **The old 8081 preview initially served stale compiled code.** It was
   replaced with a fresh Flutter Web server; the current 390×844 page has no
   new console/page errors.
5. **FastAPI was unavailable at the start because no Uvicorn process was
    listening on port 8000.** Starting it with the backend virtual environment
    restored health/login access; PostgreSQL and local CORS then passed checks.
6. **The default analyzer exits nonzero on informational lints.** It reports
   15 `unnecessary_underscores` infos and no errors or warnings.

## 4. Bugs fixed and safety changes

- Connected the active Flutter provider and workflows to backend APIs where
  endpoints exist; removed fabricated submission/OCR/AI-success results.
- Connected student uploads to actual file bytes.
- Kept remote AI evaluation provisional; teacher approval and publication are
  separate actions. Added a test proving student grade privacy before release.
- Added canonical `REMOTE_AI_URL` and `REMOTE_AI_TOKEN` settings while keeping
  the legacy backend/worker variable names supported. Remote inference remains
  disabled unless configured.
- Added an opt-in model-retention policy for the serialized remote worker;
  local evaluation still releases resources after each job. Recognized
  model/resource failures return an unavailable response without marks.
- Added a Colab notebook that installs and starts the existing AI engine,
  caches TrOCR, starts Ollama/Qwen, protects the worker with bearer auth, and
  exposes only its API through HTTPS. The notebook has not been run live.
- Added teacher-scoped XLSX export for officially released grades.
- Made unsupported registration/reset/social sign-in/profile/notification
  actions explicitly unavailable rather than showing simulated success.
- Added session initialization in the active app router and removed an unused
  auth-screen import.
- Fixed Flutter assignment parsing for decimal strings from the API and added
  tests for integer and fractional marks.
- Removed the configured-database-to-SQLite fallback so a failed configured
  database connection is surfaced rather than appearing as an empty database.
- No existing grade was edited, approved, published, or deleted. QA class,
  assignment, submission, and failed evaluation-job records were added and
  retained. No migration or destructive database operation was run.

## 5. Tests executed and actual results

- `backend\venv\Scripts\python.exe -m pytest -q` from `backend\`
  - **91 passed**, 2 deprecation warnings.
- `.venv\Scripts\python.exe -m pytest ai-engine\tests -q` from repository root
  - **157 passed**, 1 deprecation warning.
- Targeted remote tests:
  - Backend `tests\test_remote_ai.py`: **13 passed**.
  - AI-engine `tests\test_remote_worker.py` and `tests\test_pipeline.py`:
    **24 passed**.
- Colab notebook validation:
  - Valid notebook JSON; all 8 Python cells parsed successfully.
- Pylance Python syntax checks:
  - No syntax errors in the modified config, pipeline, and worker modules.
- `flutter test`
  - **13 passed** after replacing obsolete legacy-path tests and adding
    decimal-mark parser coverage.
- `flutter analyze`
  - **15 info diagnostics**, no errors or warnings; default command exits 1
    because info diagnostics are treated as fatal.
- `flutter analyze --no-fatal-infos`
  - **Succeeded**; the same 15 informational lints remain.
- `flutter build web --no-wasm-dry-run`
  - **Succeeded**, output at `build\web`.
- `backend\venv\Scripts\python.exe -m pytest tests\test_database_session.py -q`
  - **1 passed** for the configured-database fallback regression.
- Browser check of the refreshed app at 390×844
  - Dashboard rendered with QA class/assignment; **0 new console errors and
    0 page errors** after reload.
- Live PostgreSQL, API and file workflow
  - Completed against dedicated QA data; detailed stages and IDs are below.

## 6. AI inference status

- The AI engine suite passes, but that does not establish inference
  availability.
- A live evaluation job was requested for the QA image. It failed with
  `Insufficient free physical memory for TrOCR: 1.21 GiB available; at least
  8 GiB is required. No inference was started.` No OCR, Qwen call, extracted
  answer, or mark was produced.
- `REMOTE_AI_ENABLED=false`; no remote base URL or token is configured and no
  Colab worker was available. Remote contract tests use mocked responses.
- The new Colab notebook and canonical config aliases are prepared and locally
  tested, but the notebook has not been executed. No live OCR, Qwen result,
  Colab GPU allocation, or remote teacher-review workflow is verified.
- No OCR accuracy or grading accuracy is claimed.
- No fine-tuning is claimed; unverified OCR output is not treated as ground
  truth.
- The remote worker checks and resource requirements are documented in
  `REMOTE_COLAB_AI_INTEGRATION.md`. Do not bypass its RAM safety guard.
- The current release flow is teacher-controlled; AI suggestions are
  provisional and require explicit teacher approval/publication.
- The student's dashboard also contains a pre-existing, teacher-approved
  demonstration sample labeled `DEMO SAMPLE - NOT AI GENERATED` with
  `live_ai_ran=false`. It was not changed and must not be presented as a live
  OCR/model result.

## 7. Database status

- PostgreSQL connection: **VERIFIED** (`academix_db`, PostgreSQL 18.7).
- Alembic version: **VERIFIED** (`20261117_manual_reviews`).
- Live write/read verification was limited to the QA class, membership,
  assignment, rubric, submission, uploaded file, and failed evaluation job.
- An existing labeled demo evaluation is already approved/released; it was
  inspected read-only and not modified.
- Backend tests use isolated test fixtures and do not publish experimental
  grades to real records.

## 8. Frontend/backend status

- **Frontend:** current source passes 13 tests and builds; the mobile dashboard
  rendered without new browser exceptions. Analyzer has 15 info-only lints.
- **Backend:** 91 tests pass; live API, role checks, upload/preview/download,
  evaluation-job failure persistence, and export were exercised.
- **Database:** PostgreSQL connectivity and migration version verified.
- **Remote AI:** disabled/unconfigured; live Colab inference blocked.

## 9. End-to-end demo status

**PARTIAL — live API workflow verified through persistence and safe AI
failure; full grading/release remains blocked.**

Live API stages completed: teacher/student login; class creation and joining;
assignment/rubric creation and publishing; student visibility; synthetic
handwritten PNG upload; persisted original-file download and image preview;
teacher submission/job access; student denial of private evaluation access;
failed local evaluation under the RAM guard; student grade remained null; and
valid XLSX export excluded the unpublished QA submission.

OCR extraction, AI marks, teacher edits/approval, and release of a grade for
this QA submission were **not** completed. No marks were fabricated. Therefore
the requested complete teacher-to-student grading flow is **not verified** and
Academix must not be described as fully working for AI grading.

QA records retained in PostgreSQL:

- Class: `da73acec-a563-4096-9656-0295df1bbe8c`
- Assignment: `6b41ff67-7bec-4ad1-bb11-fe1e92dbfcf0`
- Submission: `e3b8ae08-0464-4014-9548-3ff5f644bc35`
- Failed evaluation job: `eb1fa7b0-4018-4213-a501-4694d8b96358`

## 10. Startup commands

### Backend API

From the repository root in PowerShell:

```powershell
cd C:\Users\SUNNY.COMPUTERS\academix\backend
.\venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000 --reload
```

Configure `backend\.env` first using `backend\.env.example` as a template.
Required settings include a valid `DATABASE_URL` and a private strong
`SECRET_KEY`. Do not paste secrets into the report or frontend.

### Remote AI worker (Colab)

Open `notebooks/Academix_Remote_AI_Colab.ipynb` in Google Colab, select a GPU
runtime, add Colab Secrets `REMOTE_AI_TOKEN` and `NGROK_AUTHTOKEN`, upload the
runtime-source ZIP when prompted, then run the notebook cells in order. From
the repository root, create that ZIP in PowerShell with:

```powershell
$source = @('ai-engine\pyproject.toml', 'ai-engine\academix_ai', 'ai-engine\evaluation', 'ai-engine\inference', 'ai-engine\preprocessing')
Compress-Archive -Path $source -DestinationPath ai-engine.zip
```

The notebook installs the existing package with:

```bash
python -m pip install -e ".[ocr,worker]"
```

The notebook starts the existing worker on port 8000 and opens an authenticated
HTTPS tunnel. It prints the temporary base URL. Configure only in
`backend\.env` (the remote token must never reach Flutter):

```dotenv
REMOTE_AI_ENABLED=true
REMOTE_AI_URL=https://<temporary-ngrok-host>
REMOTE_AI_TOKEN=<same-secret-as-Colab>
REMOTE_AI_TIMEOUT_SECONDS=900
```

The backend also accepts legacy names `REMOTE_AI_BASE_URL` and
`REMOTE_AI_API_TOKEN`.

### Flutter Web

```powershell
cd C:\Users\SUNNY.COMPUTERS\academix
flutter run -d web-server --web-hostname 127.0.0.1 --web-port 8081 --dart-define=ACADEMIX_API_BASE_URL=http://127.0.0.1:8000
```

Open `http://127.0.0.1:8081`. The API base URL can be changed with
`--dart-define=ACADEMIX_API_BASE_URL=...`; never put the remote AI token in
Flutter configuration.

## 11. Test accounts

The frontend quick-login preset uses `student@academix.app` and
`teacher@academix.app`. Both test accounts authenticated successfully against
the live API. No password or token is included in this report.

## 12. Demo workflow and recovery

1. Start PostgreSQL and confirm backend environment configuration.
2. Start FastAPI and verify its health endpoint before opening Flutter.
3. Start Flutter Web and log in using a configured test account.
4. Use the retained QA class/assignment or create fresh test-only records.
   The test PNG is synthetic and explicitly labeled; it is not OCR ground
   truth.
5. Confirm the original upload and file preview before requesting evaluation.
6. To demonstrate AI, first run the Colab notebook, configure the local backend
   with its temporary HTTPS URL and shared token, then restart FastAPI. Confirm
   authenticated worker health; this verifies liveness only.
7. Submit a synthetic instructor-owned handwritten page with a teacher-created
   rubric. Verify the persisted job, extracted text, and provisional result in
   teacher review. Compare against the original, edit/approve as the teacher,
   and explicitly publish.
8. Confirm the student sees no private evaluation or grade before publication,
   then sees the released grade; export only teacher-authorized released
   results. If Colab is unavailable, the original submission remains saved and
   no marks should be entered or published on behalf of AI.

If login fails, check FastAPI availability, `DATABASE_URL`, CORS settings, and
the API base URL. If remote evaluation fails, keep the submission, inspect the
evaluation-job error, confirm the worker/tunnel/token configuration, and use
teacher review. Do not disable RAM guards or represent a failed inference as a
grade.

## 13. Final readiness decision

**NOT READY for the requested complete AI-grading demonstration.**

The local API/database workflow, file persistence, grade privacy, frontend
build, and automated suites are verified. The blocking gap is live TrOCR/Qwen
inference; consequently the QA submission could not proceed to teacher
approval and official grade release. Use the current app only to demonstrate
the verified non-AI workflow and safe failure behavior, and clearly label the
existing manually prepared sample as non-AI.

## 14. Final live AI inference acceptance attempt (2026-12-06)

**Result: BLOCKED — no live inference was attempted.** No inference, approval,
publication, or student-grade visibility is claimed.

| Acceptance check | Result | Evidence |
|---|---|---|
| Backend/worker contract inspection | Verified at source level | The backend sends the shared `RemoteEvaluationRequest` as multipart `metadata`, repeats `files`, and sends bearer auth plus the job idempotency key. The worker validates and returns the same `RemoteEvaluationResponse` schema used by the backend client. |
| Remote AI backend configuration | Blocked | `REMOTE_AI_ENABLED=false`; no URL or token is configured. No credentials were exposed or changed. |
| Local FastAPI availability | Blocked | `127.0.0.1:8000` was not listening during this acceptance attempt. |
| Colab sign-in/runtime | Blocked | Colab opened to its home page with a **Sign in** link. No authenticated account, notebook runtime, GPU, or Colab Secrets were available to this session. |
| GPU/RAM, TrOCR, Ollama/Qwen, worker, HTTPS tunnel, remote auth/health | Not tested | No Colab runtime was available. A source-level health contract or local unit test is not a live health check. |
| Handwritten synthetic submission and real inference | Not run | No image was submitted; there is no OCR output, Qwen response, model info, or provisional assessment from this attempt. |
| Teacher review, approval, publication, student view | Not run | No live result existed to review; no grade was approved or published. |
| Existing approved demo sample/data | Preserved | The approved sample was not used. No database rows, student files, or grades were changed during this acceptance attempt. |
| Failure safeguards | Locally tested only | Backend remote tests: **13 passed**; AI worker tests: **3 passed**. These exercise mocks/test doubles and do not establish live failure behavior on Colab. |

No useful inference screenshot or Colab worker log exists because the runtime
was not started. The shared Academix browser page was not logged in and showed
only its accessibility control.

### Manual steps to complete acceptance

1. Sign in to Google Colab, open
   [notebooks/Academix_Remote_AI_Colab.ipynb](./notebooks/Academix_Remote_AI_Colab.ipynb),
   and select a GPU runtime. Add Colab Secrets `REMOTE_AI_TOKEN` (at least 32
   characters) and `NGROK_AUTHTOKEN`; grant notebook access.
2. From the repository root in PowerShell, create the runtime-source ZIP:

   ```powershell
   $source = @('ai-engine\pyproject.toml', 'ai-engine\academix_ai', 'ai-engine\evaluation', 'ai-engine\inference', 'ai-engine\preprocessing')
   Compress-Archive -Path $source -DestinationPath ai-engine.zip
   ```

3. Upload the ZIP when prompted and run notebook cells in order. Confirm the
   notebook reports at least 8 GiB available RAM, actual PyTorch GPU status,
   TrOCR loaded on the reported device, Ollama/Qwen pulled, worker started, and
   authenticated HTTPS `/health` succeeded. Health alone does not pass
   inference acceptance.
4. Set the private backend values below, using the tunnel URL from Colab and
   the same secret value. Never put the token in Flutter or a report:

   ```dotenv
   REMOTE_AI_ENABLED=true
   REMOTE_AI_URL=https://<temporary-ngrok-host>
   REMOTE_AI_TOKEN=<same-secret-as-Colab>
   REMOTE_AI_TIMEOUT_SECONDS=900
   ```

5. Start PostgreSQL and FastAPI:

   ```powershell
   cd C:\Users\SUNNY.COMPUTERS\academix\backend
   .\venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000 --reload
   ```

   Then start Flutter Web using the command in section 10 and log in with the
   configured test accounts.
6. Create a test-only class/assignment with an explicit rubric. Handwrite the
   answer on a new synthetic page clearly labeled for testing; upload it via
   the student workflow. Do not use the approved demo sample or real student
   work.
7. Verify the persisted job, original image, OCR text, question marks,
   feedback, and model metadata in teacher review. Compare to the original,
   edit/approve as the teacher, publish explicitly, then log in as the student
   and verify the grade is visible only after publication. Check `ollama ps`
   and `nvidia-smi` after inference to verify actual GPU allocation.
8. Record the actual OCR/model response and capture screenshots/logs, then
   update this report. If any dependency fails, record the job as failed or
   needs-review; do not enter or publish invented marks.
