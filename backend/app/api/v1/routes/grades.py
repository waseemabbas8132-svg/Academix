from __future__ import annotations

from io import BytesIO

from fastapi import APIRouter, Depends, Query
from fastapi.responses import Response
from openpyxl import Workbook
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.v1.routes.auth import UserPublic, require_role
from app.database.session import get_db
from app.models.assignment import Assignment
from app.models.classroom import AcademicClass
from app.models.submission import Submission
from app.services.assignments import get_owned_class

router = APIRouter()


@router.get("/teacher/grades/export")
def export_released_grades(
    class_id: str | None = Query(default=None),
    current_user: UserPublic = Depends(require_role("teacher")),
    db: Session = Depends(get_db),
) -> Response:
    if class_id is not None:
        get_owned_class(db, class_id, current_user)

    statement = (
        select(Submission, Assignment, AcademicClass)
        .join(Assignment, Submission.assignment_id == Assignment.id)
        .join(AcademicClass, Assignment.class_id == AcademicClass.id)
        .where(
            Assignment.teacher_id == current_user.email,
            Submission.status == "graded",
            Submission.marks_obtained.is_not(None),
        )
        .order_by(AcademicClass.name, Assignment.title, Submission.student_id)
    )
    if class_id is not None:
        statement = statement.where(Assignment.class_id == class_id)
    rows = db.execute(statement).all()

    workbook = Workbook()
    worksheet = workbook.active
    worksheet.title = "Released grades"
    worksheet.append(
        [
            "Student ID",
            "Class",
            "Assignment",
            "Marks",
            "Maximum marks",
            "Graded at (UTC)",
            "Teacher feedback",
        ]
    )
    for submission, assignment, classroom in rows:
        worksheet.append(
            [
                submission.student_id,
                classroom.name,
                assignment.title,
                float(submission.marks_obtained),
                float(assignment.total_marks),
                submission.graded_at.isoformat() if submission.graded_at else None,
                submission.teacher_feedback,
            ]
        )
    worksheet.freeze_panes = "A2"
    worksheet.auto_filter.ref = worksheet.dimensions

    output = BytesIO()
    workbook.save(output)
    return Response(
        content=output.getvalue(),
        media_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        headers={
            "Content-Disposition": 'attachment; filename="academix_released_grades.xlsx"',
            "Cache-Control": "no-store",
        },
    )
