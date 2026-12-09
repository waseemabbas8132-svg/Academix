from __future__ import annotations

from datetime import UTC, datetime, timedelta
from decimal import Decimal
from types import SimpleNamespace
from uuid import uuid4

import httpx
import pytest
from academix_ai.remote_contracts import (
    RemoteEvaluationRequest,
    RemoteEvaluationResponse,
)
from fastapi.testclient import TestClient

from app.api.v1.routes import assignments
from app.core.config import Settings
from app.main import app
from app.models.ai_evaluation import EvaluationJob
from app.models.assignment_rubric import AssignmentRubric
from app.models.submission import Submission
from app.services import ai_evaluation_service
from app.services.remote_ai_client import RemoteAIClient, RemoteAIError, RemoteAIProtocolError
from conftest import (
    TEST_STUDENT_EMAIL,
    TEST_TEACHER_EMAIL,
    TestSessionLocal,
    login_test_user,
)

client = TestClient(app)
TOKEN = "remote-ai-test-token-" + ("x" * 32)


def _headers(email: str, role: str = "teacher") -> dict[str, str]:
    token = login_test_user(client, email, role)
    return {"Authorization": f"Bearer {token}"}


def _create_submission() -> tuple[str, str, str, str]:
    teacher_headers = _headers(TEST_TEACHER_EMAIL)
    classroom = client.post(
        "/api/v1/classes",
        headers=teacher_headers,
        json={"name": f"Remote AI {uuid4().hex[:8]}", "section": "A", "subject": "Science"},
    ).json()
    assignment = client.post(
        f"/api/v1/classes/{classroom['id']}/assignments",
        headers=teacher_headers,
        json={
            "title": f"Remote assignment {uuid4().hex[:8]}",
            "instructions": "Answer question 1.",
            "total_marks": "10",
            "due_date": (datetime.now(UTC) + timedelta(days=1)).isoformat(),
        },
    ).json()
    client.patch(
        f"/api/v1/assignments/{assignment['id']}/publish",
        headers=teacher_headers,
        json={"is_published": True},
    )
    rubric = client.put(
        f"/api/v1/assignments/{assignment['id']}/rubric",
        headers=teacher_headers,
        json={
            "teacher_instructions": "Use the supplied rubric.",
            "questions": [
                {"question_id": "q1", "prompt": "Explain the concept.", "max_marks": "10"}
            ],
        },
    )
    assert rubric.status_code == 200
    student_headers = _headers(TEST_STUDENT_EMAIL, "student")
    joined = client.post(
        "/api/v1/classes/join",
        headers=student_headers,
        json={"class_code": classroom["class_code"]},
    )
    assert joined.status_code == 201
    submitted = client.post(
        f"/api/v1/assignments/{assignment['id']}/submissions",
        headers=student_headers,
        data={"submission_text": "Question 1: a supported answer."},
    )
    assert submitted.status_code == 201
    return (
        assignment["id"],
        submitted.json()["id"],
        teacher_headers["Authorization"],
        student_headers["Authorization"],
    )


def _remote_request(submission_id: str = "submission-1", assignment_id: str = "assignment-1"):
    return RemoteEvaluationRequest(
        submission_id=submission_id,
        assignment_id=assignment_id,
        submission_text="Question 1: a supported answer.",
        assignment_total_marks=Decimal("10"),
        assignment_instructions="Answer the question.",
        questions=[
            {
                "question_id": "q1",
                "prompt": "Explain the concept.",
                "maximum_marks": Decimal("10"),
            }
        ],
    )


def _response(
    *,
    submission_id: str = "submission-1",
    assignment_id: str = "assignment-1",
    extracted_text: str = "Question 1: a supported answer.",
    marks: Decimal | None = Decimal("8"),
    total_marks: Decimal | None = Decimal("8"),
    evaluation_status: str = "completed",
    schema_validated: bool = True,
    needs_review: bool = False,
) -> RemoteEvaluationResponse:
    return RemoteEvaluationResponse(
        contract_version="1",
        submission_id=submission_id,
        assignment_id=assignment_id,
        extracted_text=extracted_text,
        segments=(
            [
                {
                    "text": extracted_text,
                    "page_number": None,
                    "source": "typed_submission",
                    "needs_review": False,
                }
            ]
            if extracted_text
            else []
        ),
        questions=[
            {
                "question_id": "q1",
                "answer": extracted_text,
                "marks": marks,
                "maximum_marks": Decimal("10"),
                "confidence": 0.9 if marks is not None else 0,
                "feedback": "Good explanation."
                if marks is not None
                else "Teacher review required.",
                "explanation": "Supported by the cited response.",
                "evidence": ["a supported answer"] if marks is not None else [],
                "needs_review": needs_review,
            }
        ],
        maximum_marks=Decimal("10"),
        total_marks=total_marks,
        feedback="Provisional evaluation."
        if total_marks is not None
        else "Teacher review required.",
        evaluation_status=evaluation_status,
        schema_validated=schema_validated,
        model_info={
            "ocr_model": "microsoft/trocr-base-handwritten",
            "grading_model": "qwen2.5:3b",
            "worker_version": "test",
        },
    )


def _settings() -> Settings:
    return Settings(
        ai_evaluation_mode="real",
        remote_ai_enabled=True,
        remote_ai_base_url="https://worker.example.test",
        remote_ai_api_token=TOKEN,
        remote_ai_timeout_seconds=0.1,
    )


def test_remote_settings_accepts_new_and_legacy_environment_names(monkeypatch):
    monkeypatch.setenv("REMOTE_AI_URL", "https://new-worker.example.test")
    monkeypatch.setenv("REMOTE_AI_TOKEN", TOKEN)
    current = Settings(_env_file=None)
    assert current.remote_ai_base_url == "https://new-worker.example.test"
    assert current.remote_ai_api_token == TOKEN

    monkeypatch.delenv("REMOTE_AI_URL")
    monkeypatch.delenv("REMOTE_AI_TOKEN")
    monkeypatch.setenv("REMOTE_AI_BASE_URL", "https://legacy-worker.example.test")
    monkeypatch.setenv("REMOTE_AI_API_TOKEN", TOKEN)
    legacy = Settings(_env_file=None)
    assert legacy.remote_ai_base_url == "https://legacy-worker.example.test"
    assert legacy.remote_ai_api_token == TOKEN


def test_remote_health_request_authenticates_and_validates_worker_health():
    def handler(request: httpx.Request) -> httpx.Response:
        assert request.headers["Authorization"] == f"Bearer {TOKEN}"
        return httpx.Response(200, json={"status": "ok", "worker_version": "1"})

    remote = RemoteAIClient(_settings(), transport=httpx.MockTransport(handler))
    assert remote.health() == {"status": "ok", "worker_version": "1"}


def test_remote_client_rejects_weak_tokens_and_non_tls_remote_urls():
    with pytest.raises(RemoteAIError, match="32 characters"):
        RemoteAIClient(
            Settings(
                remote_ai_enabled=True,
                remote_ai_base_url="https://worker.example.test",
                remote_ai_api_token="short",
            )
        )
    with pytest.raises(RemoteAIError, match="HTTPS"):
        RemoteAIClient(
            Settings(
                remote_ai_enabled=True,
                remote_ai_base_url="http://worker.example.test",
                remote_ai_api_token=TOKEN,
            )
        )


def test_remote_evaluation_success_uses_idempotency_key_and_contract():
    expected = _response()

    def handler(request: httpx.Request) -> httpx.Response:
        assert request.headers["Authorization"] == f"Bearer {TOKEN}"
        assert request.headers["Idempotency-Key"] == "job-0123456789"
        assert b"%22submission_id%22%3A%22submission-1%22" in request.content
        return httpx.Response(200, json=expected.model_dump(mode="json"))

    remote = RemoteAIClient(_settings(), transport=httpx.MockTransport(handler))
    result = remote.evaluate(
        _remote_request(),
        files=[],
        idempotency_key="job-0123456789",
    )
    assert result.submission_id == "submission-1"
    assert result.questions[0].marks == Decimal("8")


def test_remote_evaluation_timeout_retries_then_fails():
    calls = 0

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal calls
        calls += 1
        raise httpx.ReadTimeout("worker timed out", request=request)

    remote = RemoteAIClient(_settings(), transport=httpx.MockTransport(handler))
    with pytest.raises(RemoteAIError, match="timed out"):
        remote.evaluate(_remote_request(), files=[], idempotency_key="job-0123456789")
    assert calls == 3


def test_invalid_remote_json_is_rejected():
    remote = RemoteAIClient(
        _settings(),
        transport=httpx.MockTransport(lambda request: httpx.Response(200, content=b"not-json")),
    )
    with pytest.raises(RemoteAIProtocolError, match="schema validation"):
        remote.evaluate(_remote_request(), files=[], idempotency_key="job-0123456789")


def test_empty_ocr_response_requires_teacher_review_without_a_grade():
    response = _response(
        extracted_text="",
        marks=None,
        total_marks=None,
        evaluation_status="needs_review",
        schema_validated=False,
        needs_review=True,
    )
    snapshot = {
        "submission_id": "submission-1",
        "assignment_id": "assignment-1",
        "assignment_total_marks": 10,
        "questions": [SimpleNamespace(question_id="q1", max_marks=Decimal("10"))],
    }
    _, result, review_ready = ai_evaluation_service._remote_result(response, snapshot)
    assert result.suggested_total is None
    assert result.needs_review is True
    assert review_ready is False


def test_remote_marks_above_question_maximum_are_rejected():
    response = _response(
        marks=Decimal("11"),
        total_marks=None,
        evaluation_status="needs_review",
        schema_validated=False,
        needs_review=True,
    )
    snapshot = {
        "submission_id": "submission-1",
        "assignment_id": "assignment-1",
        "assignment_total_marks": 10,
        "questions": [SimpleNamespace(question_id="q1", max_marks=Decimal("10"))],
    }
    with pytest.raises(ValueError, match="out of range"):
        ai_evaluation_service._remote_result(response, snapshot)


def test_wrong_remote_submission_id_is_rejected():
    response = _response(submission_id="another-submission")
    snapshot = {
        "submission_id": "submission-1",
        "assignment_id": "assignment-1",
        "assignment_total_marks": 10,
        "questions": [SimpleNamespace(question_id="q1", max_marks=Decimal("10"))],
    }
    with pytest.raises(ValueError, match="submission ID"):
        ai_evaluation_service._remote_result(response, snapshot)


def _create_job(submission_id: str) -> str:
    with TestSessionLocal() as db:
        submission = db.get(Submission, submission_id)
        assert submission is not None
        rubric = db.query(AssignmentRubric).filter_by(assignment_id=submission.assignment_id).one()
        job = EvaluationJob(
            submission_id=submission_id,
            requested_by=TEST_TEACHER_EMAIL,
            source_updated_at=submission.updated_at,
            rubric_updated_at=rubric.updated_at,
            status="pending",
        )
        db.add(job)
        db.commit()
        return job.id


def _run_job_with_remote_response(
    monkeypatch,
    submission_id: str,
    response: RemoteEvaluationResponse | Exception,
) -> str:
    job_id = _create_job(submission_id)
    monkeypatch.setattr(ai_evaluation_service, "SessionLocal", TestSessionLocal)
    monkeypatch.setattr(ai_evaluation_service, "get_settings", _settings)

    class FakeRemoteClient:
        def __init__(self):
            pass

        def evaluate(self, request, *, files, idempotency_key):
            assert request.submission_id == submission_id
            assert idempotency_key == job_id
            if isinstance(response, Exception):
                raise response
            return response

    monkeypatch.setattr(ai_evaluation_service, "RemoteAIClient", FakeRemoteClient)
    ai_evaluation_service.process_evaluation_job(job_id)
    return job_id


def test_valid_remote_result_stays_private_until_teacher_approves_and_publishes(
    monkeypatch,
):
    assignment_id, submission_id, _, _ = _create_submission()
    response = _response(submission_id=submission_id, assignment_id=assignment_id)
    job_id = _run_job_with_remote_response(monkeypatch, submission_id, response)

    with TestSessionLocal() as db:
        submission = db.get(Submission, submission_id)
        job = db.get(EvaluationJob, job_id)
        assert submission is not None and job is not None
        assert submission.status == "submitted"
        assert submission.marks_obtained is None
        assert job.status == "completed"
        assert job.evaluation is not None
        evaluation_id = job.evaluation.id
        assert job.evaluation.suggested_total == Decimal("8")
        assert job.evaluation.review_status == "pending"
        assert job.evaluation.approved_by is None
        assert job.evaluation.approved_at is None
        assert job.evaluation.approved_marks is None
        assert job.evaluation.teacher_feedback is None
        audit = [
            item for item in job.evaluation.feedback_items if item.kind == "remote_ai_assessment"
        ]
        assert len(audit) == 1
        assert audit[0].details["release_status"] == "awaiting_teacher_approval"
        assert audit[0].details["approval_required"] is True
        assert audit[0].details["grade_published"] is False
        assert audit[0].details["idempotency_key"] == job_id
        assert audit[0].details["worker_version"] == "test"
        assert audit[0].details["schema_validated"] is True

    ai_evaluation_service.process_evaluation_job(job_id)

    with TestSessionLocal() as db:
        job = db.get(EvaluationJob, job_id)
        assert job is not None and job.evaluation is not None
        assert (
            len(
                [
                    item
                    for item in job.evaluation.feedback_items
                    if item.kind == "remote_ai_assessment"
                ]
            )
            == 1
        )

    teacher_headers = _headers(TEST_TEACHER_EMAIL)
    student_headers = _headers(TEST_STUDENT_EMAIL, "student")
    private_before_publish = client.get(
        f"/api/v1/student/submissions/{submission_id}",
        headers=student_headers,
    )
    assert private_before_publish.status_code == 200
    assert private_before_publish.json()["status"] == "submitted"
    assert private_before_publish.json()["marks_obtained"] is None

    approved = client.post(
        f"/api/v1/evaluations/{evaluation_id}/approve",
        headers=teacher_headers,
        json={
            "marks_obtained": "8.00",
            "teacher_feedback": "Reviewed and approved.",
            "question_marks": {"q1": "8.00"},
        },
    )
    assert approved.status_code == 200, approved.text
    assert approved.json()["review_status"] == "approved"
    still_private = client.get(
        f"/api/v1/student/submissions/{submission_id}",
        headers=student_headers,
    )
    assert still_private.json()["status"] == "submitted"
    assert still_private.json()["marks_obtained"] is None

    published = client.post(
        f"/api/v1/evaluations/{evaluation_id}/publish",
        headers=teacher_headers,
    )
    assert published.status_code == 200, published.text
    assert published.json()["status"] == "graded"
    released = client.get(
        f"/api/v1/student/submissions/{submission_id}",
        headers=student_headers,
    )
    assert released.json()["status"] == "graded"
    assert released.json()["marks_obtained"] == "8.00"


def test_needs_review_result_is_audited_without_publishing(monkeypatch):
    assignment_id, submission_id, _, _ = _create_submission()
    response = _response(
        submission_id=submission_id,
        assignment_id=assignment_id,
        extracted_text="",
        marks=None,
        total_marks=None,
        evaluation_status="needs_review",
        schema_validated=False,
        needs_review=True,
    )
    job_id = _run_job_with_remote_response(monkeypatch, submission_id, response)

    with TestSessionLocal() as db:
        submission = db.get(Submission, submission_id)
        job = db.get(EvaluationJob, job_id)
        assert submission is not None and job is not None
        assert submission.status == "submitted"
        assert submission.marks_obtained is None
        assert job.status == "completed"
        assert job.evaluation is not None
        assert job.evaluation.review_status == "pending"
        assert job.evaluation.suggested_total is None
        assert job.evaluation.approved_by is None
        assert job.evaluation.approved_at is None
        assert job.evaluation.approved_marks is None
        assert job.evaluation.teacher_feedback is None
        audit = next(
            item for item in job.evaluation.feedback_items if item.kind == "remote_ai_assessment"
        )
        assert audit.details["release_status"] == "needs_review"
        assert audit.details["approval_required"] is True
        assert audit.details["grade_published"] is False


def test_invalid_remote_protocol_response_fails_without_creating_evaluation(monkeypatch):
    _, submission_id, _, _ = _create_submission()
    job_id = _run_job_with_remote_response(
        monkeypatch,
        submission_id,
        RemoteAIProtocolError("worker returned invalid evaluation data"),
    )

    with TestSessionLocal() as db:
        submission = db.get(Submission, submission_id)
        job = db.get(EvaluationJob, job_id)
        assert submission is not None and job is not None
        assert submission.status == "submitted"
        assert submission.marks_obtained is None
        assert job.status == "failed"
        assert job.error_summary == "REMOTE_AI_INVALID_RESPONSE"
        assert job.evaluation is None


def test_simulated_evaluation_is_explicit_and_does_not_load_real_models(monkeypatch):
    _, submission_id, _, _ = _create_submission()
    job_id = _create_job(submission_id)
    monkeypatch.setattr(ai_evaluation_service, "SessionLocal", TestSessionLocal)
    monkeypatch.setattr(
        ai_evaluation_service,
        "get_settings",
        lambda: Settings(ai_evaluation_mode="simulated", remote_ai_enabled=True),
    )
    monkeypatch.setattr(
        ai_evaluation_service,
        "create_pipeline",
        lambda: pytest.fail("Simulated mode must not load a real AI pipeline."),
    )

    ai_evaluation_service.process_evaluation_job(job_id)

    with TestSessionLocal() as db:
        submission = db.get(Submission, submission_id)
        job = db.get(EvaluationJob, job_id)
        assert submission is not None and job is not None
        assert submission.status == "submitted"
        assert submission.marks_obtained is None
        assert job.status == "completed"
        assert job.evaluation is not None
        evaluation = job.evaluation
        assert evaluation.model_name == "Simulated AI Evaluation"
        assert evaluation.model_version == "demo-deterministic-v1"
        assert evaluation.review_status == "pending"
        assert evaluation.approved_by is None
        assert evaluation.approved_at is None
        assert evaluation.approved_marks is None
        assert evaluation.teacher_feedback is None
        simulated_audit = next(
            item
            for item in evaluation.feedback_items
            if item.kind == "simulated_ai_evaluation"
        )
        assert simulated_audit.details["provider"] == "simulated"
        assert simulated_audit.details["live_ai_ran"] is False
        assert "Real AI inference is disabled" in simulated_audit.message


def test_submission_persists_and_queues_remote_evaluation_when_enabled(monkeypatch):
    queued: list[str] = []
    monkeypatch.setattr(assignments, "get_settings", _settings)
    monkeypatch.setattr(assignments, "submit_evaluation_job", queued.append)

    _, submission_id, _, _ = _create_submission()

    assert len(queued) == 1
    with TestSessionLocal() as db:
        job = db.get(EvaluationJob, queued[0])
        assert job is not None
        assert job.submission_id == submission_id
        assert job.status == "pending"


def test_worker_requires_token_and_deduplicates_same_evaluation(monkeypatch):
    from academix_ai import remote_worker

    monkeypatch.setenv("REMOTE_AI_API_TOKEN", TOKEN)
    remote_worker._idempotency_cache.clear()
    calls = 0
    result = _response(submission_id="sub-worker", assignment_id="assign-worker")

    def run_evaluation(request, uploaded_files):
        nonlocal calls
        calls += 1
        return result

    monkeypatch.setattr(remote_worker, "_run_evaluation", run_evaluation)
    worker_client = TestClient(remote_worker.app)
    unauthenticated = worker_client.get("/health")
    assert unauthenticated.status_code == 401
    headers = {
        "Authorization": f"Bearer {TOKEN}",
        "Idempotency-Key": "worker-job-012345",
    }
    metadata = _remote_request("sub-worker", "assign-worker").model_dump_json()
    upload = [("files", ("answer.png", b"\x89PNG\r\n\x1a\nsample-image-bytes", "image/png"))]
    assert worker_client.get("/health", headers=headers).status_code == 200
    for _ in range(2):
        response = worker_client.post(
            "/v1/evaluate",
            headers=headers,
            data={"metadata": metadata},
            files=upload,
        )
        assert response.status_code == 200, response.text
    assert calls == 1

    changed = _remote_request("another-submission", "assign-worker").model_dump_json()
    conflict = worker_client.post(
        "/v1/evaluate",
        headers=headers,
        data={"metadata": changed},
    )
    assert conflict.status_code == 409

    text_headers = {
        "Authorization": f"Bearer {TOKEN}",
        "Idempotency-Key": "worker-text-012345",
    }
    typed_metadata = _remote_request(
        "sub-worker",
        "assign-worker",
    ).model_copy(update={"submission_text": "A typed answer."}).model_dump_json()
    text_response = worker_client.post(
        "/v1/evaluate",
        headers=text_headers,
        data={"metadata": typed_metadata},
    )
    assert text_response.status_code == 200, text_response.text
    assert calls == 2
