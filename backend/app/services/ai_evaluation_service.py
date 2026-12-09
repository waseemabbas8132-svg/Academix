from __future__ import annotations

import logging
import hashlib
import threading
from collections.abc import Sequence
from concurrent.futures import Future, ThreadPoolExecutor
from datetime import UTC, datetime, timedelta
from decimal import Decimal
from functools import lru_cache
from typing import Any

from academix_ai.contracts import (
    EvaluationResult,
    ExtractedDocument,
    QuestionScore,
    TextSegment,
)
from academix_ai.remote_contracts import RemoteEvaluationRequest, RemoteEvaluationResponse
from sqlalchemy import delete, select, update
from sqlalchemy.orm import Session, selectinload

from app.core.config import get_settings
from app.database.session import SessionLocal
from app.models.ai_evaluation import (
    AIEvaluation,
    EvaluationFeedback,
    EvaluationJob,
    ExtractedAnswer,
    QuestionEvaluation,
)
from app.models.assignment import Assignment
from app.models.assignment_rubric import AssignmentRubric
from app.models.submission import Submission
from app.services.file_storage import get_file_storage
from app.services.remote_ai_client import RemoteAIClient

logger = logging.getLogger(__name__)
settings = get_settings()
_executor = ThreadPoolExecutor(
    max_workers=settings.ai_max_concurrent_jobs,
    thread_name_prefix="academix-evaluation",
)
_processing_limit = threading.BoundedSemaphore(1)


@lru_cache(maxsize=1)
def create_pipeline():
    from academix_ai.evaluation_pipeline import EvaluationPipeline
    from evaluation.answer_evaluator import OllamaAnswerEvaluator
    from preprocessing.handwritten_ocr import TrOCRHandwritingRecognizer

    return EvaluationPipeline(
        recognizer=TrOCRHandwritingRecognizer(
            settings.ai_ocr_model,
            local_files_only=settings.ai_ocr_local_files_only,
        ),
        evaluator=OllamaAnswerEvaluator(
            base_url=settings.ai_ollama_base_url,
            model_name=settings.ai_ollama_model,
            timeout_seconds=settings.ai_model_timeout_seconds,
        ),
        max_pages=settings.ai_processing_max_pages,
        max_total_bytes=settings.ai_processing_max_bytes,
        low_confidence_threshold=settings.ai_ocr_low_confidence_threshold,
    )


def submit_evaluation_job(job_id: str) -> Future[None]:
    return _executor.submit(process_evaluation_job, job_id)


def _snapshot_job(job_id: str):
    with SessionLocal() as db:
        job = db.scalar(
            select(EvaluationJob)
            .options(selectinload(EvaluationJob.extracted_answers))
            .where(EvaluationJob.id == job_id)
        )
        if job is None or job.status != "pending":
            return None

        claimed = db.execute(
            update(EvaluationJob)
            .where(
                EvaluationJob.id == job_id,
                EvaluationJob.status == "pending",
            )
            .values(
                status="processing",
                started_at=datetime.now(UTC),
                completed_at=None,
                error_summary=None,
                attempt_count=EvaluationJob.attempt_count + 1,
                updated_at=datetime.now(UTC),
            )
        )
        if claimed.rowcount != 1:
            db.rollback()
            return None
        db.commit()

        submission = db.scalar(
            select(Submission)
            .options(selectinload(Submission.attachments))
            .where(Submission.id == job.submission_id)
        )
        if submission is None:
            job.status = "failed"
            job.error_summary = "SUBMISSION_NOT_FOUND"
            job.completed_at = datetime.now(UTC)
            job.updated_at = datetime.now(UTC)
            db.commit()
            return None
        if _to_utc(job.source_updated_at) != _to_utc(submission.updated_at):
            job.status = "failed"
            job.error_summary = "SUBMISSION_CHANGED"
            job.completed_at = datetime.now(UTC)
            job.updated_at = datetime.now(UTC)
            db.commit()
            return None
        assignment = db.get(Assignment, submission.assignment_id)
        if assignment is None:
            job.status = "failed"
            job.error_summary = "ASSIGNMENT_NOT_FOUND"
            job.completed_at = datetime.now(UTC)
            job.updated_at = datetime.now(UTC)
            db.commit()
            return None
        rubric = db.scalar(
            select(AssignmentRubric)
            .options(selectinload(AssignmentRubric.questions))
            .where(AssignmentRubric.assignment_id == assignment.id)
        )
        if not _same_optional_instant(
            job.rubric_updated_at,
            rubric.updated_at if rubric is not None else None,
        ):
            job.status = "failed"
            job.error_summary = "RUBRIC_CHANGED"
            job.completed_at = datetime.now(UTC)
            job.updated_at = datetime.now(UTC)
            db.commit()
            return None
        attachments = [
            (item.original_filename, item.content_type, item.storage_key)
            for item in submission.attachments
        ]
        return {
            "attempt_count": job.attempt_count,
            "submission_id": submission.id,
            "source_updated_at": submission.updated_at,
            "submission_text": submission.submission_text,
            "assignment_id": assignment.id,
            "assignment_instructions": assignment.instructions,
            "assignment_total_marks": float(assignment.total_marks),
            "assignment_model_answer": rubric.model_answer if rubric else None,
            "teacher_instructions": rubric.teacher_instructions if rubric else None,
            "questions": list(rubric.questions) if rubric else [],
            "attachments": attachments,
        }


def _to_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


def _same_optional_instant(
    first: datetime | None,
    second: datetime | None,
) -> bool:
    if first is None or second is None:
        return first is second
    return _to_utc(first) == _to_utc(second)


def _remote_request(
    snapshot: dict[str, Any],
) -> RemoteEvaluationRequest:
    from decimal import Decimal

    return RemoteEvaluationRequest(
        submission_id=snapshot["submission_id"],
        assignment_id=snapshot["assignment_id"],
        submission_text=snapshot["submission_text"],
        assignment_total_marks=Decimal(str(snapshot["assignment_total_marks"])),
        assignment_instructions=snapshot["assignment_instructions"],
        teacher_instructions=snapshot["teacher_instructions"],
        assignment_model_answer=snapshot["assignment_model_answer"],
        questions=[
            {
                "question_id": question.question_id,
                "prompt": question.prompt,
                "maximum_marks": question.max_marks,
                "model_answer": question.model_answer,
                "acceptable_answers": question.acceptable_answers or [],
                "criteria": question.criteria or [],
                "partial_credit_rules": question.partial_credit_rules or [],
            }
            for question in snapshot["questions"]
        ],
    )


def _remote_result(
    response: RemoteEvaluationResponse,
    snapshot: dict[str, Any],
) -> tuple[ExtractedDocument, EvaluationResult, bool]:
    from decimal import Decimal

    questions = {question.question_id: question for question in snapshot["questions"]}
    returned = {question.question_id: question for question in response.questions}
    if response.submission_id != snapshot["submission_id"]:
        raise ValueError("Remote response submission ID did not match the evaluation job.")
    if response.assignment_id != snapshot["assignment_id"]:
        raise ValueError("Remote response assignment ID did not match the evaluation job.")
    if not response.feedback.strip():
        raise ValueError("Remote response is missing overall feedback.")
    if set(returned) != set(questions):
        raise ValueError("Remote response did not include exactly the rubric questions.")
    persisted_text = "\n".join(
        segment.text for segment in response.segments if segment.text.strip()
    )
    if response.extracted_text != persisted_text:
        raise ValueError("Remote extracted text did not match its persisted segments.")
    expected_maximum = sum(
        (Decimal(str(question.max_marks)) for question in questions.values()),
        Decimal(0),
    )
    if response.maximum_marks != expected_maximum:
        raise ValueError("Remote response maximum marks did not match the rubric.")
    if response.maximum_marks > Decimal(str(snapshot["assignment_total_marks"])):
        raise ValueError("Remote response rubric maximum exceeds the assignment maximum.")

    scores: list[QuestionScore] = []
    for question_id, question in questions.items():
        score = returned[question_id]
        question_maximum = Decimal(str(question.max_marks))
        if not score.feedback.strip() or not score.explanation.strip():
            raise ValueError(f"Remote response for question {question_id} is missing feedback.")
        if (
            score.answer.strip()
            and " ".join(score.answer.split()).casefold()
            not in " ".join(response.extracted_text.split()).casefold()
        ):
            raise ValueError(f"Remote answer for question {question_id} is not in extracted text.")
        if score.maximum_marks != question_maximum:
            raise ValueError(f"Remote maximum for question {question_id} did not match the rubric.")
        if score.marks is not None and (
            not score.marks.is_finite() or score.marks < 0 or score.marks > question_maximum
        ):
            raise ValueError(f"Remote marks for question {question_id} are out of range.")
        scores.append(
            QuestionScore(
                question_id=question_id,
                suggested_marks=float(score.marks) if score.marks is not None else None,
                max_marks=float(question_maximum),
                confidence=score.confidence,
                explanation=score.explanation,
                feedback=score.feedback,
                evidence=tuple(score.evidence),
                needs_review=score.needs_review,
            )
        )

    review_ready = (
        response.evaluation_status == "completed"
        and response.schema_validated
        and bool(response.extracted_text.strip())
        and response.total_marks is not None
        and all(score.suggested_marks is not None and not score.needs_review for score in scores)
        and bool(response.feedback.strip())
    )
    if review_ready:
        calculated_total = sum(
            (
                Decimal(str(score.suggested_marks))
                for score in scores
                if score.suggested_marks is not None
            ),
            Decimal(0),
        )
        if response.total_marks != calculated_total or response.total_marks > Decimal(
            str(snapshot["assignment_total_marks"])
        ):
            raise ValueError("Remote total marks failed arithmetic or assignment-bound validation.")
    elif response.total_marks is not None:
        raise ValueError("A needs-review remote response cannot include a total grade.")

    extracted = ExtractedDocument(
        segments=tuple(
            TextSegment(
                text=segment.text,
                page_number=segment.page_number,
                source=segment.source,
                confidence=segment.confidence,
                needs_review=segment.needs_review,
            )
            for segment in response.segments
        ),
        warnings=tuple(response.warnings),
    )
    evaluation = EvaluationResult(
        questions=tuple(scores),
        suggested_total=float(response.total_marks) if review_ready else None,
        maximum_marks=float(response.maximum_marks),
        confidence=min((score.confidence for score in scores), default=0.0),
        explanation=response.feedback,
        feedback=response.feedback,
        needs_review=not review_ready,
        model_name=response.model_info.grading_model,
        model_version=f"remote-worker-{response.model_info.worker_version}",
        warnings=tuple(response.warnings),
        metadata={
            "remote_worker": True,
            "schema_validated": response.schema_validated,
            "evaluation_status": response.evaluation_status,
        },
    )
    return extracted, evaluation, review_ready


def _failure_summary(error: Exception) -> str:
    from academix_ai.resource_guard import InferenceMemoryError
    from evaluation.answer_evaluator import EvaluationUnavailable
    from preprocessing.handwritten_ocr import OCRUnavailable
    from preprocessing.text_extractor import DocumentRejected

    from app.services.remote_ai_client import RemoteAIError, RemoteAIProtocolError

    if isinstance(error, InferenceMemoryError):
        return str(error)[:500]
    if isinstance(error, RemoteAIProtocolError):
        return "REMOTE_AI_INVALID_RESPONSE"
    if isinstance(error, RemoteAIError):
        return "REMOTE_AI_UNAVAILABLE"
    if isinstance(error, OCRUnavailable):
        return "OCR_MODEL_UNAVAILABLE"
    if isinstance(error, EvaluationUnavailable):
        return "LOCAL_EVALUATION_MODEL_UNAVAILABLE"
    if isinstance(error, DocumentRejected):
        return str(error)[:500]
    return "PROCESSING_FAILED"


def _compare_with_peers(
    db: Session,
    *,
    assignment_id: str,
    submission_id: str,
    current_text: str,
) -> list[EvaluationFeedback]:
    from evaluation.similarity_checker import compare_answers

    rows = db.execute(
        select(
            EvaluationJob.submission_id,
            ExtractedAnswer.text,
        )
        .join(Submission, Submission.id == EvaluationJob.submission_id)
        .join(ExtractedAnswer, ExtractedAnswer.job_id == EvaluationJob.id)
        .where(
            Submission.assignment_id == assignment_id,
            EvaluationJob.submission_id != submission_id,
            EvaluationJob.status == "completed",
        )
        .order_by(EvaluationJob.completed_at.desc())
        .limit(settings.ai_similarity_max_segments)
    ).all()
    peer_texts: dict[str, list[str]] = {}
    for peer_id, text in rows:
        if peer_id not in peer_texts and len(peer_texts) >= settings.ai_similarity_max_peers:
            continue
        peer_texts.setdefault(peer_id, []).append(text)
    peers = [(peer_id, "\n".join(parts)[:20000]) for peer_id, parts in peer_texts.items()]

    findings = compare_answers(
        submission_id,
        current_text[:20000],
        peers,
        max_tokens=settings.ai_similarity_max_tokens,
    )
    return [
        EvaluationFeedback(
            kind="similarity_signal",
            message=(
                "Potentially similar wording was found in another submission. "
                "This is an investigation signal, not proof of misconduct."
            ),
            similarity_score=match.score,
            other_submission_id=match.other_submission_id,
            details={"matching_segments": list(match.matching_segments)},
        )
        for match in findings
    ]


def _simulated_evaluation(snapshot: dict[str, Any]):
    submission_id = str(snapshot["submission_id"])
    digest = hashlib.sha256(submission_id.encode("utf-8")).digest()
    questions = []
    total = Decimal("0")
    maximum = Decimal("0")
    from academix_ai.contracts import (
        EvaluationResult,
        ExtractedDocument,
        QuestionScore,
        TextSegment,
    )

    for index, question in enumerate(snapshot["questions"]):
        question_maximum = Decimal(str(question.max_marks))
        maximum += question_maximum
        ratio = (68 + digest[index % len(digest)] % 18) / 100
        marks = (question_maximum * Decimal(str(ratio))).quantize(Decimal("0.01"))
        total += marks
        questions.append(
            QuestionScore(
                question_id=question.question_id,
                suggested_marks=float(marks),
                max_marks=float(question_maximum),
                confidence=0.72,
                explanation=(
                    "Demo-generated provisional score based on the assignment rubric. "
                    "No handwriting OCR or real AI inference was performed."
                ),
                feedback=(
                    "Simulated feedback: review this answer against the stated criteria "
                    "and adjust the marks before publication."
                ),
                evidence=("Simulated sample text only",),
                needs_review=True,
            )
        )

    segments = tuple(
        TextSegment(
            text=(
                f"SIMULATED SAMPLE TEXT for rubric question {question.question_id}: "
                "This is demo-generated placeholder text, not OCR output."
            ),
            page_number=index + 1,
            source="simulated_demo",
            confidence=None,
            needs_review=True,
        )
        for index, question in enumerate(snapshot["questions"])
    )
    extracted = ExtractedDocument(
        segments=segments,
        warnings=("Real AI inference is disabled in demo mode.",),
    )
    result = EvaluationResult(
        questions=tuple(questions),
        suggested_total=float(total),
        maximum_marks=float(maximum),
        confidence=0.72,
        explanation="Simulated AI Evaluation: this is demo-generated provisional analysis.",
        feedback="Demo-generated feedback. Real AI inference is disabled in demo mode.",
        needs_review=True,
        model_name="Simulated AI Evaluation",
        model_version="demo-deterministic-v1",
        warnings=("Real AI inference is disabled in demo mode.",),
        metadata={"provider": "simulated", "live_ai_ran": False},
    )
    return extracted, result


def process_evaluation_job(job_id: str) -> None:
    with _processing_limit:
        snapshot = None
        try:
            snapshot = _snapshot_job(job_id)
            if snapshot is None:
                return

            storage = get_file_storage()
            from academix_ai.contracts import QuestionInput
            from inference.evaluation_pipeline import EvaluationRequest

            evaluation_settings = get_settings()
            mode = evaluation_settings.ai_evaluation_mode.strip().lower()
            if mode not in {"simulated", "real"}:
                mode = "simulated"
            remote_enabled = mode == "real" and evaluation_settings.remote_ai_enabled
            remote_review_ready = False
            remote_response: RemoteEvaluationResponse | None = None
            if mode == "simulated":
                extracted, result = _simulated_evaluation(snapshot)
            elif remote_enabled:
                remote_files = [
                    (
                        filename,
                        content_type,
                        storage.resolve(storage_key).read_bytes(),
                    )
                    for filename, content_type, storage_key in snapshot["attachments"]
                ]
                remote_response = RemoteAIClient().evaluate(
                    _remote_request(snapshot),
                    files=remote_files,
                    idempotency_key=job_id,
                )
                extracted, result, remote_review_ready = _remote_result(
                    remote_response,
                    snapshot,
                )
            else:
                files = [
                    (filename, storage.resolve(storage_key).read_bytes())
                    for filename, _, storage_key in snapshot["attachments"]
                ]
                questions = tuple(
                    QuestionInput(
                        question_id=question.question_id,
                        prompt=question.prompt,
                        max_marks=float(question.max_marks),
                        model_answer=question.model_answer,
                        acceptable_answers=tuple(question.acceptable_answers or ()),
                        criteria=tuple(question.criteria or ()),
                        partial_credit_rules=tuple(question.partial_credit_rules or ()),
                        assignment_model_answer=snapshot["assignment_model_answer"],
                        teacher_instructions=snapshot["teacher_instructions"],
                    )
                    for question in snapshot["questions"]
                )
                request = EvaluationRequest(
                    submission_id=snapshot["submission_id"],
                    submission_text=snapshot["submission_text"],
                    files=files,
                    questions=questions,
                    assignment_total_marks=snapshot["assignment_total_marks"],
                )
                pipeline = create_pipeline()
                extracted = pipeline.extract(request)
                result = pipeline.evaluate(request, extracted)

            if not _persist_extracted_answers(job_id, snapshot, extracted.segments):
                return

            with SessionLocal() as db:
                job = db.get(EvaluationJob, job_id, with_for_update=True)
                if (
                    job is None
                    or job.status != "processing"
                    or job.attempt_count != snapshot["attempt_count"]
                ):
                    return
                current_submission = db.scalar(
                    select(Submission)
                    .where(Submission.id == snapshot["submission_id"])
                    .with_for_update()
                )
                if current_submission is None or _to_utc(current_submission.updated_at) != _to_utc(
                    snapshot["source_updated_at"]
                ):
                    job.status = "failed"
                    job.error_summary = "SUBMISSION_CHANGED"
                    job.completed_at = datetime.now(UTC)
                    job.updated_at = datetime.now(UTC)
                    db.commit()
                    return
                if remote_review_ready and (
                    current_submission.status == "graded"
                    or current_submission.marks_obtained is not None
                ):
                    job.status = "failed"
                    job.error_summary = "GRADE_ALREADY_RELEASED"
                    job.completed_at = datetime.now(UTC)
                    job.updated_at = datetime.now(UTC)
                    db.commit()
                    return
                current_rubric_updated_at = db.scalar(
                    select(AssignmentRubric.updated_at).where(
                        AssignmentRubric.assignment_id == snapshot["assignment_id"]
                    )
                )
                if not _same_optional_instant(
                    job.rubric_updated_at,
                    current_rubric_updated_at,
                ):
                    job.status = "failed"
                    job.error_summary = "RUBRIC_CHANGED"
                    job.completed_at = datetime.now(UTC)
                    job.updated_at = datetime.now(UTC)
                    db.commit()
                    return
                evaluation = AIEvaluation(
                    job_id=job_id,
                    suggested_total=(
                        Decimal(str(result.suggested_total))
                        if result.suggested_total is not None
                        else None
                    ),
                    maximum_marks=Decimal(str(result.maximum_marks)),
                    confidence=result.confidence,
                    explanation=result.explanation[:10000],
                    feedback=result.feedback[:10000],
                    model_name=result.model_name[:255],
                    model_version=result.model_version[:255],
                    review_status="pending",
                    approved_by=None,
                    approved_at=None,
                    approved_marks=None,
                    teacher_feedback=None,
                )
                db.add(evaluation)
                db.flush()
                db.add_all(
                    QuestionEvaluation(
                        evaluation_id=evaluation.id,
                        question_id=score.question_id,
                        suggested_marks=(
                            Decimal(str(score.suggested_marks))
                            if score.suggested_marks is not None
                            else None
                        ),
                        maximum_marks=Decimal(str(score.max_marks)),
                        confidence=score.confidence,
                        explanation=score.explanation[:10000],
                        feedback=score.feedback[:10000],
                        evidence=list(score.evidence),
                        needs_review=score.needs_review,
                    )
                    for score in result.questions
                )
                db.add_all(
                    EvaluationFeedback(
                        evaluation_id=evaluation.id,
                        kind="processing_warning",
                        message=warning[:2000],
                        details={},
                    )
                    for warning in result.warnings
                )
                if mode == "simulated":
                    db.add(
                        EvaluationFeedback(
                            evaluation_id=evaluation.id,
                            kind="simulated_ai_evaluation",
                            message=(
                                "Simulated AI Evaluation — demo-generated feedback only. "
                                "Real AI inference is disabled in demo mode."
                            ),
                            details={
                                "provider": "simulated",
                                "live_ai_ran": False,
                                "ocr_output": "not_available",
                            },
                        )
                    )
                if mode == "real":
                    peer_feedback = _compare_with_peers(
                        db,
                        assignment_id=snapshot["assignment_id"],
                        submission_id=snapshot["submission_id"],
                        current_text=extracted.text,
                    )
                    for finding in peer_feedback:
                        finding.evaluation_id = evaluation.id
                    db.add_all(peer_feedback)
                if remote_enabled:
                    if remote_response is None:
                        raise RuntimeError("Remote evaluation response was not retained.")
                    db.add(
                        EvaluationFeedback(
                            evaluation_id=evaluation.id,
                            kind="remote_ai_assessment",
                            message=(
                                "Remote AI result is provisional and requires teacher review. "
                                "No grade was released."
                            ),
                            details={
                                "release_status": (
                                    "needs_review"
                                    if result.needs_review
                                    else "awaiting_teacher_approval"
                                ),
                                "approval_required": True,
                                "grade_published": False,
                                "idempotency_key": job_id,
                                "worker_version": remote_response.model_info.worker_version,
                                "schema_validated": remote_response.schema_validated,
                                "evaluation_status": remote_response.evaluation_status,
                            },
                        )
                    )
                job.status = "completed"
                job.completed_at = datetime.now(UTC)
                job.updated_at = datetime.now(UTC)
                db.commit()
        except Exception as error:
            logger.exception("AI evaluation job %s failed.", job_id)
            with SessionLocal() as db:
                job = db.get(EvaluationJob, job_id, with_for_update=True)
                if (
                    job is not None
                    and job.status == "processing"
                    and snapshot is not None
                    and job.attempt_count == snapshot["attempt_count"]
                ):
                    job.status = "failed"
                    job.error_summary = _failure_summary(error)
                    job.completed_at = datetime.now(UTC)
                    job.updated_at = datetime.now(UTC)
                    db.commit()


def _persist_extracted_answers(
    job_id: str,
    snapshot: dict[str, Any],
    segments: Sequence[TextSegment],
) -> bool:
    with SessionLocal() as db:
        job = db.get(EvaluationJob, job_id, with_for_update=True)
        if (
            job is None
            or job.status != "processing"
            or job.attempt_count != snapshot["attempt_count"]
        ):
            return False

        submission = db.get(Submission, snapshot["submission_id"])
        current_rubric_updated_at = db.scalar(
            select(AssignmentRubric.updated_at).where(
                AssignmentRubric.assignment_id == snapshot["assignment_id"]
            )
        )
        if submission is None or _to_utc(submission.updated_at) != _to_utc(
            snapshot["source_updated_at"]
        ):
            job.status = "failed"
            job.error_summary = "SUBMISSION_CHANGED"
        elif not _same_optional_instant(
            job.rubric_updated_at,
            current_rubric_updated_at,
        ):
            job.status = "failed"
            job.error_summary = "RUBRIC_CHANGED"
        else:
            db.execute(delete(ExtractedAnswer).where(ExtractedAnswer.job_id == job_id))
            db.add_all(
                ExtractedAnswer(
                    job_id=job_id,
                    segment_number=index,
                    page_number=segment.page_number,
                    text=segment.text,
                    source=segment.source,
                    ocr_confidence=segment.confidence,
                    needs_review=segment.needs_review,
                )
                for index, segment in enumerate(segments)
            )
            db.commit()
            return True

        job.completed_at = datetime.now(UTC)
        job.updated_at = datetime.now(UTC)
        db.commit()
        return False


def recover_pending_evaluation_jobs() -> None:
    """Requeue persisted pending work and fail jobs stranded by a process exit."""
    stale_before = datetime.now(UTC) - timedelta(minutes=settings.ai_stale_job_timeout_minutes)
    with SessionLocal() as db:
        stale = list(
            db.scalars(
                select(EvaluationJob).where(
                    EvaluationJob.status == "processing",
                    EvaluationJob.updated_at < stale_before,
                )
            ).all()
        )
        for job in stale:
            job.status = "failed"
            job.error_summary = "WORKER_RESTARTED"
            job.completed_at = datetime.now(UTC)
        pending = list(
            db.scalars(select(EvaluationJob.id).where(EvaluationJob.status == "pending")).all()
        )
        db.commit()
    for job_id in pending:
        submit_evaluation_job(job_id)


def create_job_snapshot(
    db: Session,
    *,
    submission: Submission,
    teacher_email: str,
) -> EvaluationJob:
    assignment = db.get(Assignment, submission.assignment_id)
    if assignment is None:
        raise ValueError("Submission assignment no longer exists.")
    rubric_updated_at = db.scalar(
        select(AssignmentRubric.updated_at).where(AssignmentRubric.assignment_id == assignment.id)
    )
    job = EvaluationJob(
        submission_id=submission.id,
        requested_by=teacher_email,
        source_updated_at=submission.updated_at,
        rubric_updated_at=rubric_updated_at,
        status="pending",
        attempt_count=0,
    )
    db.add(job)
    return job
