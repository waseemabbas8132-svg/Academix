from __future__ import annotations

from decimal import Decimal
from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, model_validator

MarkValue = Annotated[Decimal, Field(ge=0, max_digits=8, decimal_places=2)]


class RemoteQuestionInput(BaseModel):
    model_config = ConfigDict(extra="forbid")

    question_id: str = Field(min_length=1, max_length=64)
    prompt: str = Field(min_length=1, max_length=4000)
    maximum_marks: MarkValue
    model_answer: str | None = Field(default=None, max_length=10000)
    acceptable_answers: list[str] = Field(default_factory=list, max_length=20)
    criteria: list[dict[str, object]] = Field(default_factory=list, max_length=30)
    partial_credit_rules: list[str] = Field(default_factory=list, max_length=30)


class RemoteEvaluationRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    contract_version: Literal["1"] = "1"
    submission_id: str = Field(min_length=1, max_length=36)
    assignment_id: str = Field(min_length=1, max_length=36)
    submission_text: str | None = Field(default=None, max_length=50000)
    assignment_total_marks: MarkValue
    assignment_instructions: str = Field(max_length=20000)
    teacher_instructions: str | None = Field(default=None, max_length=10000)
    assignment_model_answer: str | None = Field(default=None, max_length=30000)
    questions: list[RemoteQuestionInput] = Field(min_length=1, max_length=50)

    @model_validator(mode="after")
    def validate_questions(self) -> RemoteEvaluationRequest:
        question_ids = [question.question_id.casefold() for question in self.questions]
        if len(question_ids) != len(set(question_ids)):
            raise ValueError("Question IDs must be unique.")
        question_maxima = sum(
            (question.maximum_marks for question in self.questions),
            Decimal(0),
        )
        if question_maxima > self.assignment_total_marks:
            raise ValueError("Question maxima exceed the assignment maximum.")
        return self


class RemoteTextSegment(BaseModel):
    model_config = ConfigDict(extra="forbid")

    text: str = Field(max_length=50000)
    page_number: int | None = Field(default=None, ge=1)
    source: str = Field(min_length=1, max_length=40)
    confidence: float | None = Field(default=None, ge=0, le=1)
    needs_review: bool


class RemoteQuestionResult(BaseModel):
    model_config = ConfigDict(extra="forbid")

    question_id: str = Field(min_length=1, max_length=64)
    answer: str = Field(max_length=50000)
    marks: MarkValue | None
    maximum_marks: MarkValue
    confidence: float = Field(ge=0, le=1)
    feedback: str = Field(max_length=10000)
    explanation: str = Field(max_length=10000)
    evidence: list[str] = Field(default_factory=list, max_length=20)
    needs_review: bool


class RemoteModelInfo(BaseModel):
    model_config = ConfigDict(extra="forbid")

    ocr_model: str = Field(min_length=1, max_length=255)
    grading_model: str = Field(min_length=1, max_length=255)
    worker_version: str = Field(min_length=1, max_length=100)


class RemoteEvaluationResponse(BaseModel):
    model_config = ConfigDict(extra="forbid")

    contract_version: Literal["1"]
    submission_id: str = Field(min_length=1, max_length=36)
    assignment_id: str = Field(min_length=1, max_length=36)
    extracted_text: str = Field(max_length=200000)
    segments: list[RemoteTextSegment] = Field(max_length=1000)
    questions: list[RemoteQuestionResult] = Field(max_length=50)
    maximum_marks: MarkValue
    total_marks: MarkValue | None
    feedback: str = Field(max_length=20000)
    evaluation_status: Literal["completed", "needs_review"]
    schema_validated: bool
    model_info: RemoteModelInfo
    warnings: list[str] = Field(default_factory=list, max_length=100)

    @model_validator(mode="after")
    def validate_result(self) -> RemoteEvaluationResponse:
        question_ids = [question.question_id.casefold() for question in self.questions]
        if len(question_ids) != len(set(question_ids)):
            raise ValueError("Question result IDs must be unique.")
        question_maxima = sum(
            (question.maximum_marks for question in self.questions),
            Decimal(0),
        )
        if question_maxima != self.maximum_marks:
            raise ValueError("Maximum marks must equal the sum of question maxima.")
        if self.evaluation_status == "completed":
            if (
                not self.schema_validated
                or not self.extracted_text.strip()
                or not self.feedback.strip()
            ):
                raise ValueError("A completed result needs validated, non-empty model output.")
            if not self.questions or any(
                question.marks is None
                or question.needs_review
                or not question.answer.strip()
                or not question.feedback.strip()
                or not question.evidence
                or any(
                    quotation.casefold() not in question.answer.casefold()
                    for quotation in question.evidence
                )
                for question in self.questions
            ):
                raise ValueError(
                    "A completed result needs scored questions with answer-grounded evidence."
                )
            calculated = sum(
                (question.marks for question in self.questions if question.marks is not None),
                Decimal(0),
            )
            if self.total_marks != calculated:
                raise ValueError("Total marks must equal the sum of question marks.")
        elif self.total_marks is not None:
            raise ValueError("A needs-review result must not contain a total mark.")
        return self
