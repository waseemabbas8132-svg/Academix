# Academix Final Demo Readiness Report

Audit date: 2026-12-05
Repository: Academix

## 1. Project architecture inspected

The project contains three main components:

- Flutter application under `lib/`, with Web, Android, iOS, Windows, macOS, and Linux targets.
- FastAPI backend under `backend/app/`, with versioned routes under `/api/v1`.
- Separate Python AI engine under `ai-engine/`, with preprocessing, OCR, Ollama evaluation, resource guards, and tests.

Main frontend entry points:

- `lib/main.dart`
- `lib/app/academix_app.dart`
- `lib/app/router/app_router.dart`
- Teacher, student, class, assignment, submission, AI evaluation, manual review, and attachment screens under `lib/features/`.

Backend areas:

- Authentication and role checks: `backend/app/api/v1/routes/auth.py`, `backend/app/core/security.py`
- Classes and memberships: `backend/app/api/v1/routes/classes.py`
- Announcements: `backend/app/api/v1/routes/announcements.py`
- Assignments and submissions: `backend/app/api/v1/routes/assignments.py`
- AI jobs and review: `backend/app/api/v1/routes/ai_evaluations.py`
- Manual reviews and grade release: `backend/app/api/v1/routes/submission_reviews.py`
- File preview/download: `backend/app/api/v1/routes/file_previews.py` and the assignment routes
- SQLAlchemy models in `backend/app/models/`
- Alembic migrations in `backend/migrations/versions/`

Database:

- PostgreSQL is configured by `DATABASE_URL`.
- The live local database is reachable and uses PostgreSQL.
- Required tables include classes, memberships, announcements, assignments, rubrics, submissions, uploaded files, AI jobs/evaluation tables, and manual review tables.
- Alembic is at head revision `20261117_manual_reviews`.

AI:

- TrOCR checkpoint: `microsoft/trocr-base-handwritten`
- Local grading model: `qwen2.5:3b` through Ollama on loopback
- OCR and Qwen inference are orchestrated by the backend and execute outside Flutter.
- The resource guard requires at least 8 GiB of available physical memory.

## 2. Features verified

| Feature | Status | Evidence |
|---|---|---|
| FastAPI startup | PASS | Live Uvicorn server started at `127.0.0.1:8000`; health returned `{"status":"ok"}` |
| PostgreSQL connection | PASS | Live PostgreSQL dialect and `SELECT 1` succeeded; Alembic tables inspected |
| Alembic migrations | PASS | Migration head is `20261117_manual_reviews` |
| Demo teacher/student login | PASS | Live login returned user objects and JWTs for both demo accounts |
| JWT `/auth/me` | PASS | Teacher and student tokens returned 200 |
| Teacher/student role restrictions | PASS | Teacher endpoints rejected the student with 403; student endpoints rejected the teacher with 403 |
| Teacher/student dashboards | PASS | Live dashboard endpoints returned 200 for the matching role |
| Class visibility and membership APIs | PASS | Teacher and student class lists were populated; live demo class was visible |
| Class roster and details APIs | PASS | Live roster returned 200; student class-details route required student membership as designed |
| Announcements | PASS | Teacher and student live reads returned 200 |
| Assignment list and published visibility | PASS | Live demo assignment was published and visible to the demo student |
| Assignment submission records | PASS | Live demo submission records and statuses were retrieved |
| File upload storage implementation | PASS | Backend tests cover upload and revisions; live demo record has one uploaded DOCX |
| File download | PASS | Live authenticated download returned 200 and the DOCX content type |
| Teacher submission review context | PASS | Live review endpoint returned rubric questions, source files, official status, and marks |
| Teacher manual review roster/history | PASS | Live roster and history endpoints returned 200 |
| Released grade privacy/data separation | PASS | Source grade data is separated from public released manual-review content; no manual-review record was fabricated |
| Student grade display | PASS | Live student submission payload exposed the official demo grade `24.00 / 30.00` |
| AI evaluation persistence/readback | PASS | Live demo evaluation job and evaluation were read successfully |
| AI sample labeling | PASS | Existing live sample explicitly identified itself as a manual demonstration sample, not AI-generated |
| OCR and Qwen unit/integration safeguards | PASS | AI suite passed resource guards, validation, extraction, and fallback tests |
| Backend test suite | PASS | 76 backend tests passed |
| AI engine test suite | PASS | 151 AI engine tests passed |
| Flutter static analysis | PASS | `flutter analyze` found no issues |
| Flutter full test suite | PASS | 38 Flutter tests passed after the narrow-layout fix |
| Flutter Web build | PASS | `flutter build web` completed successfully |
| Flutter Web HTTP output | PASS | Built output served successfully at `http://127.0.0.1:8080/` |

## 3. Features not working

| Feature | Status | Detail |
|---|---|---|
| Live TrOCR inference | BLOCKED | Cached checkpoint exists, but the RAM guard stopped inference with only about 3.1 GiB available against an 8 GiB minimum |
| Live Qwen 2.5 3B inference | BLOCKED | Ollama has `qwen2.5:3b` and loopback API is reachable, but the 8 GiB RAM guard stopped evaluation |
| Excel export | FAIL | No `.xlsx`/Excel export implementation or route was found in backend or frontend source |
| Live browser visual/console automation | NOT TESTED | No shared browser session was available; the Web build and HTTP serving were verified without browser console automation |
| New destructive end-to-end database mutation | NOT TESTED | Existing demo records were used; no real or demo grade was modified and no experimental AI marks were published |

## 4. Bugs discovered

1. Narrow-width dashboard pagination used a `Row`, causing a 124-pixel RenderFlex overflow in the 360-pixel dashboard widget test.
2. No Excel export implementation or route was found.
3. The live AI model inference tests cannot run with the current free-memory level.
4. The existing demo submission is grade-released in the legacy submission flow but has no manual `SubmissionReview` record. It is therefore not a valid test of the manual question-release workflow.

## 5. Bugs fixed

- Changed the dashboard pagination `Row` to a responsive `Wrap` with centered wrapping and 8-pixel spacing.
- Re-ran the targeted 360-pixel dashboard test; it passed.
- Re-ran the complete Flutter test suite; all 38 tests passed.

No unrelated existing changes or database records were altered.

## 6. Tests executed and actual results

Commands and results:

- Backend: `python -m pytest -q` -> 76 passed, 2 warnings
- AI engine: `python -m pytest -q` -> 151 passed
- Flutter analysis: `flutter analyze` -> no issues
- Flutter tests: `flutter test` -> 38 passed
- Targeted dashboard test: passed
- Flutter Web build: `flutter build web` -> built `build\web`
- Live FastAPI health: returned 200 `status=ok`
- Live PostgreSQL: PostgreSQL dialect, database tables, and `SELECT 1` verified
- Live teacher/student login and role checks: passed
- Live demo class, assignment, announcement, submission, review, and file-download calls: passed where implemented
- Live TrOCR/Qwen smoke attempts: blocked by RAM guard

## 7. AI inference status

- Ollama is running and exposes `qwen2.5:3b`.
- The local Hugging Face cache contains `models--microsoft--trocr-base-handwritten`.
- The local machine reports about 3.1 GiB available physical memory, below the required 8 GiB.
- TrOCR loading was attempted only to the resource guard and was refused.
- Qwen evaluation was attempted only to the resource guard and was refused.
- No OCR text or AI marks are represented here as ground truth.
- The project is not fine-tuned and has no valid claim of deployed OCR or grading accuracy.
- The existing demo evaluation is explicitly labeled as prepared sample text and no-AI-run data.
- Teacher-review fallback remains the safe demo path.

## 8. Database status

- PostgreSQL port 5432 is reachable.
- Live database tables were inspected and all expected model groups exist.
- Alembic reports migration head `20261117_manual_reviews`.
- A dedicated live demo class, demo assignment, and demo submissions already exist.
- One demo submission is graded at `24.00 / 30.00`.
- Existing real/demo records were not modified or republished.

## 9. Frontend/backend status

Backend: ready for local demo. It starts, authenticates demo accounts, applies role restrictions, serves dashboards/classes/assignments/reviews/files, and connects to PostgreSQL.

Frontend: ready for build and test; the narrow-width dashboard bug was fixed and all Flutter tests pass. Browser visual interaction and console/network automation remain unavailable in the current session.

## 10. End-to-end demo status

**PARTIAL PASS / SAFE FALLBACK**

The following stages were actually exercised:

1. Student login: PASS
2. Student class visibility: PASS
3. Student assignment visibility: PASS
4. Existing demo submission attachment download: PASS
5. Teacher review context and rubric: PASS
6. AI evaluation readback: PASS as a clearly labeled non-AI sample
7. Student official demo grade readback: PASS
8. Teacher manual review roster: PASS

The following stages could not be executed live:

- Live handwritten OCR extraction
- Live Qwen provisional scoring
- Creation and publication of a new test submission
- Manual save/approve/release of a new submission
- Excel export

Use the existing demo fixture only for UI demonstration and state that OCR and AI did not run.

## 11. Exact commands to start all services

From the repository root on Windows:

### Backend

```powershell
cd C:\Users\SUNNY.COMPUTERS\academix\backend
..\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000 --reload
```

Health:

```text
http://127.0.0.1:8000/api/v1/health
```

### Ollama/Qwen

```powershell
ollama serve
ollama pull qwen2.5:3b
```

Ollama must remain at loopback `127.0.0.1:11434`.

### AI engine setup/smoke tests

There is no separate production AI HTTP server. The AI pipeline is loaded by the backend.

```powershell
cd C:\Users\SUNNY.COMPUTERS\academix\ai-engine
..\.venv\Scripts\python.exe -m pytest
```

TrOCR cache can be downloaded only if the machine has sufficient memory and network access:

```powershell
cd C:\Users\SUNNY.COMPUTERS\academix
.\.venv\Scripts\python.exe -c "from transformers import TrOCRProcessor, VisionEncoderDecoderModel; name='microsoft/trocr-base-handwritten'; TrOCRProcessor.from_pretrained(name); VisionEncoderDecoderModel.from_pretrained(name)"
```

Do not run live inference if the RAM guard reports less than 8 GiB available.

### Flutter Web

```powershell
cd C:\Users\SUNNY.COMPUTERS\academix
flutter pub get
flutter run -d chrome
```

Production-style build:

```powershell
flutter build web
cd build\web
..\..\.\.venv\Scripts\python.exe -m http.server 8080
```

Open `http://127.0.0.1:8080/`.

## 12. Required environment variables

Backend variables include:

- `DATABASE_URL`
- `SECRET_KEY`
- `JWT_ALGORITHM`
- `ACCESS_TOKEN_EXPIRE_MINUTES`
- `CORS_ALLOWED_ORIGINS`
- `AI_OLLAMA_BASE_URL`
- `AI_OLLAMA_MODEL`
- `AI_OCR_MODEL`
- `AI_OCR_LOCAL_FILES_ONLY`
- `UPLOAD_MAX_FILE_SIZE_BYTES`
- `UPLOAD_STORAGE_PATH`

Do not copy live secrets into the repository or report.

## 13. Test accounts

Configured demo accounts:

- Teacher: `teacher@academix.app`
- Student: `student@academix.app`

Passwords are implementation demo credentials already configured in the application. They are not repeated here.

## 14. Demo workflow

Use the dedicated demo class and existing demo data:

1. Log in as the demo teacher or student.
2. Open the class named `ACADEMIX TODAY DEMO - Water Cycle`.
3. Open the published `DEMO: Water Cycle` assignment.
4. Open the demo student submission.
5. Download the attached DOCX.
6. Open teacher review and show the three rubric questions and source file.
7. Open the AI evaluation screen only to explain that the existing evaluation is a manually prepared sample; no OCR or Qwen inference ran.
8. Use teacher manual review controls only if creating a genuinely new review; do not alter the existing grade.
9. Show the demo student's existing official grade.

Do not present the sample text or marks as OCR/Qwen output.

## 15. Recovery instructions

- If FastAPI cannot start: verify PostgreSQL is running, `DATABASE_URL` is correct, and port 8000 is available.
- If database fallback occurs: confirm `academix.db`/PostgreSQL is not being used unexpectedly; inspect startup logs before continuing.
- If login fails: confirm the demo account and environment are active.
- If Ollama fails: run `ollama serve`, verify `127.0.0.1:11434/api/tags`, and confirm `qwen2.5:3b` is installed.
- If TrOCR fails: do not disable the RAM guard. Free memory or move to a sufficiently provisioned host.
- If Flutter does not serve: stop stale Flutter processes, run `flutter clean` only if dependency/cache state is corrupted, then rerun `flutter pub get`.
- If Excel export is required: it is currently a missing feature and needs implementation plus export-specific tests before demo use.

## 16. Remaining limitations

- Live AI inference is blocked by local memory.
- No accuracy measurement or fine-tuned model claim is supported.
- OCR predictions may require teacher review and must not be used as labels.
- Excel export is not implemented.
- Browser console and visual automation were not available.
- The legacy `/grade` route can create an official status directly, while the manual review flow requires explicit save/review/release. For reliable privacy, demo the manual review workflow only.
- The existing demo grade is a legacy/manual sample, not a newly executed AI result.

## 17. Final readiness decision

**CONDITIONALLY READY FOR A SAFE LOCAL DEMO**

PASS: backend startup, PostgreSQL, migrations, JWT, role restrictions, live class/assignment/announcement/submission read paths, file download, manual-review screens/data, Flutter analysis/tests/build, and the labeled non-AI demo fixture.

BLOCKED: live TrOCR and live Qwen inference because available memory is below the enforced 8 GiB guard.

FAIL: Excel export is absent.

NOT TESTED: browser-level console/overflow automation and live creation/approval/publish of a new AI-powered submission.
