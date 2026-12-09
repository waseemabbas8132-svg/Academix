# Academix Frontend Integration Report

## Result

The active Flutter app uses FastAPI for supported authentication, class,
assignment, submission, evaluation-review, grade, and export workflows. This
verification started the API against the configured PostgreSQL database and
completed the live class/assignment/upload/evaluation-failure/privacy/export
workflow with retained QA data. Live OCR and grade release remain blocked.

The active app entry point is `lib/main.dart`, routed through
`lib/app/app.dart`. The previous integration findings below have been addressed
where matching backend APIs exist. Unsupported backend capabilities display
unavailable messaging rather than simulated success.

## Integration work completed

- Added an API-backed `AcademiXProvider` with session restoration, login/logout,
  classes, assignments, announcements, submissions, teacher evaluation review,
  approval, publication, and released-grade reads.
- Added authenticated API/repository mappings and secure token storage.
- Connected student uploads to selected file bytes; removed sample-file
  submission success.
- Replaced fabricated student AI results and teacher similarity/grammar scores
  with backend data.
- Kept remote AI results provisional. They remain private until a teacher
  explicitly approves and publishes the grade.
- Added a teacher-scoped XLSX export containing released grades only.
- Marked registration, password reset, social sign-in, profile editing, and
  notification persistence as unavailable because the backend has no
  corresponding endpoints.
- Added startup session restoration in the app router.
- Corrected assignment parsing for decimal strings returned by FastAPI and
  added integer/fractional parsing tests.
- Replaced tests that imported deleted architecture with focused tests for
  the active repository, models, privacy, and screens.
- Fixed the mobile empty-class button/header constraints after browser testing.

## Verification results

| Area | Status | Evidence |
|---|---|---|
| Flutter Web compilation | Verified working | `flutter build web --no-wasm-dry-run` built `build\\web`. |
| Flutter test suite | Verified working | 13 tests passed. |
| Flutter analysis | Verified with info-only lints | `flutter analyze --no-fatal-infos` succeeded; 15 `unnecessary_underscores` infos remain, with no errors/warnings. Default analyze exits nonzero on those infos. |
| Mobile dashboard render | Verified working | Fresh page at 390×844 showed the live QA class/assignment; no new console/page errors after reload. |
| Backend login and role checks | Verified working | Teacher/student JWT logins succeeded; correct-role dashboard 200, wrong-role dashboard 403. |
| Live PostgreSQL | Verified working | `academix_db`, PostgreSQL 18.7, Alembic `20261117_manual_reviews`. |
| Class, assignment, and publish flow | Verified working | Live test accounts created/joined a QA class, created/published a rubric assignment, and student API returned it. |
| Submission upload and file preview/download | Verified working | Synthetic PNG persisted; download matched original bytes and image preview returned successfully. |
| Student grade privacy and export | Verified working | Unpublished QA submission had no official grade; student evaluation request returned 403; XLSX was valid and excluded it. |
| Local AI evaluation | Blocked by external dependency | Job persisted as failed before inference: 1.21 GiB available vs. 8 GiB required. |
| Remote Colab inference | Blocked by external dependency | Remote AI disabled; no worker URL or token configured. |
| Teacher approval/release in live QA flow | Implemented but not live-tested | No valid OCR/AI assessment was produced, so no QA marks were edited or published. |

## Feature status

Statuses distinguish live verification from isolated tests and unavailable
dependencies; no mock result is counted as a live inference.

| Feature | Status | Notes |
|---|---|---|
| Teacher/student authentication and API role restrictions | Verified working | Both accounts logged in live; wrong-role routes returned 403. |
| Session restoration and every navigation action | Implemented but not live-tested | Wired to secure storage and `/auth/me`; full click-through coverage was not completed. |
| Class creation and student membership | Verified working | Live QA class created and student joined. |
| Assignment publish and student visibility | Verified working | Live QA rubric assignment was published and returned to the student. |
| Announcements | Implemented but not live-tested | Not exercised in this workflow. |
| Student file upload, preview, and download | Verified working | PNG storage/hash, download, and preview checked against the live API. |
| Teacher submission and evaluation-job access | Verified working | Authorized teacher could list the submission and read its failed job. |
| Teacher edit/approve/publish for QA submission | Implemented but not live-tested | No valid assessment was available; no marks were invented. |
| Student grade privacy before release | Verified working | QA submission remained ungraded; private evaluation endpoint returned 403. |
| Released-grade XLSX export | Verified working | Valid workbook returned; unpublished QA record was omitted. |
| Public registration, reset, OAuth, profile edits, notifications | Not implemented | Backend APIs are absent; UI reports these limits instead of simulating success. |
| Local OCR/Qwen and remote Colab | Blocked by external dependency | Low RAM guard blocked local OCR; remote configuration/worker unavailable. |

## Demo guidance and limitations

- Use the backend-configured demo accounts only after confirming FastAPI and
  PostgreSQL are running. Both account logins were verified during this run.
- Start the backend before Flutter; use the tested API base URL
  `http://127.0.0.1:8000`.
- Do not describe OCR or Qwen evaluation as operational: no live inference was
  completed, and remote configuration is absent.
- Do not show AI output as an official grade until a teacher separately
  approves and publishes it.
- The database already contains a teacher-approved, explicitly labeled
  `DEMO SAMPLE - NOT AI GENERATED` evaluation. It was inspected read-only and
  not changed; do not present it as OCR/AI output.
- The live QA submission and failed job IDs are recorded in
  `ACADEMIX_FINAL_DEMO_READINESS_REPORT.md`; the records were retained for
  repeatable inspection.
