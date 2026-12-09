from __future__ import annotations

import hashlib
import hmac
import json
import logging
import os
import threading
from collections import OrderedDict
from functools import lru_cache
from typing import Annotated

from fastapi import Depends, FastAPI, File, Form, Header, HTTPException, UploadFile
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import ValidationError

from academix_ai.contracts import QuestionInput
from academix_ai.remote_contracts import (
    RemoteEvaluationRequest,
    RemoteEvaluationResponse,
    RemoteModelInfo,
    RemoteQuestionResult,
    RemoteTextSegment,
)

WORKER_VERSION = "1"
MAX_UPLOAD_BYTES = 30 * 1024 * 1024
MAX_UPLOADS = 10
logger = logging.getLogger(__name__)
_bearer_scheme = HTTPBearer(auto_error=False)
_idempotency_lock = threading.Lock()
_idempotency_cache: OrderedDict[str, tuple[str, RemoteEvaluationResponse]] = OrderedDict()
BearerCredentials = Annotated[
    HTTPAuthorizationCredentials | None,
    Depends(_bearer_scheme),
]
app = FastAPI(
    title="Academix Remote AI Worker",
    version=WORKER_VERSION,
    openapi_url=None,
    docs_url=None,
    redoc_url=None,
)


def _configured_token() -> str:
    token = os.environ.get("REMOTE_AI_TOKEN")
    if token is None:
        token = os.environ.get("REMOTE_AI_API_TOKEN", "")
    token = token.strip()
    return token if len(token) >= 32 else ""


def _authenticate(
    credentials: BearerCredentials = None,
) -> None:
    expected = _configured_token()
    if not expected:
        raise HTTPException(
            status_code=503,
            detail="Remote AI worker authentication is not configured.",
        )
    if (
        credentials is None
        or credentials.scheme.lower() != "bearer"
        or not hmac.compare_digest(
            credentials.credentials,
            expected,
        )
    ):
        raise HTTPException(status_code=401, detail="Invalid remote AI credentials.")


@lru_cache(maxsize=1)
def _pipeline():
    from evaluation.answer_evaluator import OllamaAnswerEvaluator
    from inference.evaluation_pipeline import EvaluationPipeline
    from preprocessing.handwritten_ocr import TrOCRHandwritingRecognizer

    return EvaluationPipeline(
        recognizer=TrOCRHandwritingRecognizer(
            os.environ.get("AI_OCR_MODEL", "microsoft/trocr-base-handwritten"),
            local_files_only=True,
        ),
        evaluator=OllamaAnswerEvaluator(
            base_url=os.environ.get("AI_OLLAMA_BASE_URL", "http://127.0.0.1:11434"),
            model_name=os.environ.get("REMOTE_AI_GRADING_MODEL", "qwen2.5:3b"),
            timeout_seconds=float(os.environ.get("REMOTE_AI_MODEL_TIMEOUT_SECONDS", "240")),
            num_gpu=None,
        ),
        max_pages=int(os.environ.get("AI_PROCESSING_MAX_PAGES", "30")),
        max_total_bytes=MAX_UPLOAD_BYTES,
        low_confidence_threshold=float(os.environ.get("AI_OCR_LOW_CONFIDENCE_THRESHOLD", "0.6")),
        keep_models_loaded=True,
    )


def _release_pipeline_resources() -> None:
    from evaluation.answer_evaluator import EvaluationUnavailable

    try:
        _pipeline().close()
    except EvaluationUnavailable as error:
        logger.warning(
            "Remote worker model cleanup failed (%s).",
            type(error).__name__,
        )
    try:
        import torch
    except ImportError:
        return
    if torch.cuda.is_available():
        torch.cuda.empty_cache()


def _upload_signature(filename: str, content_type: str) -> bytes:
    suffix = filename.rsplit(".", maxsplit=1)[-1].lower() if "." in filename else ""
    allowed = {
        "pdf": ("application/pdf", b"%PDF-"),
        "jpg": ("image/jpeg", b"\xff\xd8\xff"),
        "jpeg": ("image/jpeg", b"\xff\xd8\xff"),
        "png": ("image/png", b"\x89PNG\r\n\x1a\n"),
    }
    expected = allowed.get(suffix)
    if expected is None or content_type.split(";", maxsplit=1)[0].strip().lower() != expected[0]:
        raise HTTPException(
            status_code=415,
            detail="Only matching PDF and image uploads are supported.",
        )
    return expected[1]


def _fingerprint(metadata: str, files: list[tuple[str, str, bytes]]) -> str:
    canonical = {
        "metadata": metadata,
        "files": [
            {
                "filename": filename,
                "content_type": content_type,
                "sha256": hashlib.sha256(content).hexdigest(),
            }
            for filename, content_type, content in files
        ],
    }
    return hashlib.sha256(
        json.dumps(canonical, sort_keys=True, separators=(",", ":")).encode("utf-8")
    ).hexdigest()


@app.get("/health", dependencies=[Depends(_authenticate)])
def health() -> dict[str, str]:
    return {"status": "ok", "worker_version": WORKER_VERSION}


@app.post("/v1/evaluate", response_model=RemoteEvaluationResponse)
def evaluate(
    metadata: Annotated[str, Form()],
    files: Annotated[list[UploadFile] | None, File()] = None,
    idempotency_key: Annotated[
        str,
        Header(alias="Idempotency-Key", min_length=16, max_length=128),
    ] = "",
    _: None = Depends(_authenticate),
) -> RemoteEvaluationResponse:
    files = files or []
    try:
        request = RemoteEvaluationRequest.model_validate_json(metadata)
    except ValidationError as error:
        raise HTTPException(status_code=422, detail="Evaluation metadata is invalid.") from error
    if len(files) > MAX_UPLOADS:
        raise HTTPException(status_code=413, detail="Too many uploaded files.")

    validated_files: list[tuple[str, str, bytes]] = []
    total_bytes = 0
    for upload in files:
        filename = upload.filename or ""
        content_type = upload.content_type or ""
        signature = _upload_signature(filename, content_type)
        if upload.size is not None and upload.size > MAX_UPLOAD_BYTES:
            raise HTTPException(
                status_code=413,
                detail="Remote evaluation file exceeds the size limit.",
            )
        content = upload.file.read(MAX_UPLOAD_BYTES + 1)
        total_bytes += len(content)
        if not content or len(content) > MAX_UPLOAD_BYTES or total_bytes > MAX_UPLOAD_BYTES:
            raise HTTPException(
                status_code=413,
                detail="Remote evaluation files exceed the size limit.",
            )
        if not content.startswith(signature):
            raise HTTPException(
                status_code=415,
                detail="Uploaded file content does not match its type.",
            )
        validated_files.append((filename, content_type, content))
    if not validated_files and not (request.submission_text or "").strip():
        raise HTTPException(
            status_code=422,
            detail="No answer text or supported file was supplied.",
        )

    fingerprint = _fingerprint(metadata, validated_files)
    with _idempotency_lock:
        cached = _idempotency_cache.get(idempotency_key)
        if cached is not None:
            if cached[0] != fingerprint:
                raise HTTPException(
                    status_code=409,
                    detail="Idempotency key was already used for a different request.",
                )
            _idempotency_cache.move_to_end(idempotency_key)
            return cached[1]

        from academix_ai.resource_guard import InferenceMemoryError
        from evaluation.answer_evaluator import EvaluationUnavailable
        from preprocessing.handwritten_ocr import OCRUnavailable

        try:
            result = _run_evaluation(request, validated_files)
        except (InferenceMemoryError, OCRUnavailable, EvaluationUnavailable) as error:
            _release_pipeline_resources()
            logger.warning(
                "Remote inference unavailable (%s); no result was generated.",
                type(error).__name__,
            )
            raise HTTPException(
                status_code=503,
                detail="Remote inference unavailable; no result was generated.",
            ) from error
        except RuntimeError as error:
            if "out of memory" not in str(error).casefold():
                raise
            _release_pipeline_resources()
            logger.warning("Remote inference ran out of memory; no result was generated.")
            raise HTTPException(
                status_code=503,
                detail="Remote inference ran out of memory; no result was generated.",
            ) from error
        _idempotency_cache[idempotency_key] = (fingerprint, result)
        if len(_idempotency_cache) > 500:
            _idempotency_cache.popitem(last=False)
        return result


def _run_evaluation(
    request: RemoteEvaluationRequest,
    uploaded_files: list[tuple[str, str, bytes]],
) -> RemoteEvaluationResponse:
    from evaluation.answer_evaluator import segment_answers
    from inference.evaluation_pipeline import EvaluationRequest

    combined_instructions = (
        "\n\n".join(
            part
            for part in (
                request.assignment_instructions.strip(),
                (request.teacher_instructions or "").strip(),
            )
            if part
        )
        or None
    )
    questions = tuple(
        QuestionInput(
            question_id=question.question_id,
            prompt=question.prompt,
            max_marks=float(question.maximum_marks),
            model_answer=question.model_answer,
            acceptable_answers=tuple(question.acceptable_answers),
            criteria=tuple(question.criteria),
            partial_credit_rules=tuple(question.partial_credit_rules),
            assignment_model_answer=request.assignment_model_answer,
            teacher_instructions=combined_instructions,
        )
        for question in request.questions
    )
    pipeline_request = EvaluationRequest(
        submission_id=request.submission_id,
        submission_text=request.submission_text,
        files=[(filename, content) for filename, _, content in uploaded_files],
        questions=questions,
        assignment_total_marks=float(request.assignment_total_marks),
    )
    pipeline = _pipeline()
    document = pipeline.extract(pipeline_request)
    result = pipeline.evaluate(pipeline_request, document)
    answers, segmentation_failed = segment_answers(document.text, questions)
    scores = {score.question_id: score for score in result.questions}
    complete_scores = len(scores) == len(questions) and all(
        question.question_id in scores
        and scores[question.question_id].suggested_marks is not None
        and not scores[question.question_id].needs_review
        and bool(scores[question.question_id].evidence)
        for question in questions
    )
    schema_validated = bool(
        result.questions
        and complete_scores
        and not segmentation_failed
        and not result.needs_review
        and document.text.strip()
    )
    question_results = [
        RemoteQuestionResult(
            question_id=question.question_id,
            answer=answers.get(question.question_id, ""),
            marks=score.suggested_marks,
            maximum_marks=question.max_marks,
            confidence=score.confidence,
            feedback=score.feedback,
            explanation=score.explanation,
            evidence=list(score.evidence),
            needs_review=score.needs_review or segmentation_failed,
        )
        for question in questions
        if (score := scores.get(question.question_id)) is not None
    ]
    return RemoteEvaluationResponse(
        contract_version="1",
        submission_id=request.submission_id,
        assignment_id=request.assignment_id,
        extracted_text=document.text,
        segments=[
            RemoteTextSegment(
                text=segment.text,
                page_number=segment.page_number,
                source=segment.source,
                confidence=segment.confidence,
                needs_review=segment.needs_review,
            )
            for segment in document.segments
        ],
        questions=question_results,
        maximum_marks=result.maximum_marks,
        total_marks=result.suggested_total if schema_validated else None,
        feedback=result.feedback,
        evaluation_status="completed" if schema_validated else "needs_review",
        schema_validated=schema_validated,
        model_info=RemoteModelInfo(
            ocr_model=getattr(
                pipeline.recognizer,
                "model_name",
                os.environ.get("AI_OCR_MODEL", "microsoft/trocr-base-handwritten"),
            ),
            grading_model=getattr(
                pipeline.evaluator,
                "model_name",
                os.environ.get("REMOTE_AI_GRADING_MODEL", "qwen2.5:3b"),
            ),
            worker_version=WORKER_VERSION,
        ),
        warnings=list(result.warnings),
    )
