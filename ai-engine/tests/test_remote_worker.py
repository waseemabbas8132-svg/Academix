from decimal import Decimal

import pytest
from academix_ai.remote_contracts import RemoteEvaluationResponse
from academix_ai.resource_guard import InferenceMemoryError
from fastapi.testclient import TestClient

from academix_ai import remote_worker

TOKEN = "remote-worker-test-token-" + ("x" * 32)


@pytest.fixture
def worker_client(monkeypatch):
    remote_worker._idempotency_cache.clear()
    monkeypatch.delenv("REMOTE_AI_API_TOKEN", raising=False)
    monkeypatch.delenv("REMOTE_AI_TOKEN", raising=False)
    return TestClient(remote_worker.app)


def _request_metadata() -> str:
    return (
        '{"contract_version":"1","submission_id":"submission-1",'
        '"assignment_id":"assignment-1","submission_text":null,'
        '"assignment_total_marks":"10.00","assignment_instructions":"Answer q1.",'
        '"teacher_instructions":null,"assignment_model_answer":null,"questions":['
        '{"question_id":"q1","prompt":"Explain the concept.",'
        '"maximum_marks":"10.00","model_answer":null,"acceptable_answers":[],'
        '"criteria":[],"partial_credit_rules":[]}]}'
    )


def _needs_review_response() -> RemoteEvaluationResponse:
    return RemoteEvaluationResponse(
        contract_version="1",
        submission_id="submission-1",
        assignment_id="assignment-1",
        extracted_text="",
        segments=[],
        questions=[],
        maximum_marks=Decimal("0"),
        total_marks=None,
        feedback="Inference unavailable; teacher review is required.",
        evaluation_status="needs_review",
        schema_validated=False,
        model_info={
            "ocr_model": "microsoft/trocr-base-handwritten",
            "grading_model": "qwen2.5:3b",
            "worker_version": "test",
        },
    )


def test_health_requires_authenticated_canonical_token(worker_client, monkeypatch):
    monkeypatch.setenv("REMOTE_AI_TOKEN", TOKEN)

    assert worker_client.get("/health").status_code == 401
    response = worker_client.get(
        "/health",
        headers={"Authorization": f"Bearer {TOKEN}"},
    )

    assert response.status_code == 200
    assert response.json()["status"] == "ok"


def test_evaluate_accepts_multipart_upload_and_reuses_idempotent_response(
    worker_client,
    monkeypatch,
):
    monkeypatch.setenv("REMOTE_AI_TOKEN", TOKEN)
    calls = 0

    def run_evaluation(request, uploaded_files):
        nonlocal calls
        calls += 1
        assert request.submission_id == "submission-1"
        assert uploaded_files[0][0] == "answer.png"
        assert uploaded_files[0][2].startswith(b"\x89PNG\r\n\x1a\n")
        return _needs_review_response()

    monkeypatch.setattr(remote_worker, "_run_evaluation", run_evaluation)
    headers = {
        "Authorization": f"Bearer {TOKEN}",
        "Idempotency-Key": "evaluation-job-0001",
    }
    upload = [("files", ("answer.png", b"\x89PNG\r\n\x1a\ncontent", "image/png"))]

    first = worker_client.post(
        "/v1/evaluate",
        headers=headers,
        data={"metadata": _request_metadata()},
        files=upload,
    )
    second = worker_client.post(
        "/v1/evaluate",
        headers=headers,
        data={"metadata": _request_metadata()},
        files=upload,
    )

    assert first.status_code == second.status_code == 200
    assert first.json()["evaluation_status"] == "needs_review"
    assert calls == 1


def test_evaluate_reports_memory_guard_failure_without_result(
    worker_client,
    monkeypatch,
):
    monkeypatch.setenv("REMOTE_AI_TOKEN", TOKEN)
    monkeypatch.setattr(remote_worker, "_release_pipeline_resources", lambda: None)

    def run_evaluation(request, uploaded_files):
        raise InferenceMemoryError("Insufficient free physical memory.")

    monkeypatch.setattr(remote_worker, "_run_evaluation", run_evaluation)
    response = worker_client.post(
        "/v1/evaluate",
        headers={
            "Authorization": f"Bearer {TOKEN}",
            "Idempotency-Key": "evaluation-job-0002",
        },
        data={
            "metadata": _request_metadata().replace(
                '"submission_text":null',
                '"submission_text":"Question 1 answer."',
            )
        },
    )

    assert response.status_code == 503
    assert "no result was generated" in response.json()["detail"]
