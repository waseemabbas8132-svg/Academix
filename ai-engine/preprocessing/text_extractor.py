from __future__ import annotations

import re
from dataclasses import replace
from io import BytesIO
from pathlib import PurePath
from typing import Protocol
from zipfile import BadZipFile, ZipFile

from PIL import Image

from academix_ai.contracts import ExtractedDocument, TextSegment
from preprocessing.handwritten_ocr import (
    HandwritingRecognizer,
    recognize_page,
)


class DocumentRejected(ValueError):
    pass


class OCRRecognizer(Protocol):
    model_name: str
    model_version: str

    def recognize(self, image: Image.Image): ...


_PDF_IMAGE_DOMINANT_THRESHOLD = 0.5
_PDF_MIN_TEXT_CHARACTERS_WITH_DOMINANT_IMAGE = 32
_PDF_MIN_TEXT_WORDS_WITH_DOMINANT_IMAGE = 4
_PDF_CAMSCANNER_MARKER = re.compile(
    r"\b(?:scanned\s+(?:by|with|using)\s+)?cam\s*scanner\b",
    re.IGNORECASE,
)
_PDF_PAGE_METADATA = re.compile(
    r"^(?:page|p)\s*\d+(?:\s+of\s+\d+)?$",
    re.IGNORECASE,
)
_PDF_URL = re.compile(r"^(?:https?://|www\.)\S+$", re.IGNORECASE)


def _pdf_image_coverage(page) -> float:
    page_area = page.rect.get_area()
    if page_area <= 0:
        return 0.0
    image_rectangles = [
        rectangle
        for image in page.get_images(full=True)
        if image[0] > 0
        for rectangle in page.get_image_rects(image[0])
    ]
    return min(
        sum(rectangle.get_area() for rectangle in image_rectangles) / page_area,
        1.0,
    )


def _meaningful_pdf_text(page, text: str) -> str:
    content_lines: list[str] = []
    for line in text.splitlines():
        cleaned = _PDF_CAMSCANNER_MARKER.sub("", line).strip()
        normalized = re.sub(r"[^a-z0-9]+", " ", cleaned.casefold()).strip()
        if (
            not cleaned
            or _PDF_PAGE_METADATA.fullmatch(normalized)
            or _PDF_URL.fullmatch(cleaned)
        ):
            continue
        content_lines.append(cleaned)

    content = "\n".join(content_lines).strip()
    visible_characters = [character for character in content if not character.isspace()]
    if not visible_characters:
        return ""
    readable_characters = [
        character
        for character in visible_characters
        if character.isprintable() and character != "\ufffd"
    ]
    if len(readable_characters) / len(visible_characters) < 0.8:
        return ""
    if not any(character.isalnum() for character in readable_characters):
        return ""

    if _pdf_image_coverage(page) >= _PDF_IMAGE_DOMINANT_THRESHOLD:
        alphanumeric_characters = sum(character.isalnum() for character in content)
        words = re.findall(r"\b[\w]+\b", content, flags=re.UNICODE)
        if (
            alphanumeric_characters < _PDF_MIN_TEXT_CHARACTERS_WITH_DOMINANT_IMAGE
            or len(words) < _PDF_MIN_TEXT_WORDS_WITH_DOMINANT_IMAGE
        ):
            return ""
    return content


def _extract_pdf(
    content: bytes,
    recognizer: OCRRecognizer,
    *,
    max_pages: int,
    low_confidence_threshold: float,
) -> ExtractedDocument:
    try:
        import fitz
    except ImportError as error:
        raise RuntimeError("PDF extraction requires PyMuPDF. Install the AI engine.") from error

    try:
        document = fitz.open(stream=content, filetype="pdf")
    except (fitz.FileDataError, fitz.EmptyFileError) as error:
        raise DocumentRejected('PDF file could not be decoded; no answer was inferred.') from error
    with document:
        if document.needs_pass:
            raise DocumentRejected('Password-protected PDF requires manual review.')
        if document.page_count > max_pages:
            raise DocumentRejected(f"PDF has more than the configured {max_pages} pages.")

        segments: list[TextSegment] = []
        warnings: list[str] = []
        for page_index, page in enumerate(document):
            page_number = page_index + 1
            raw_text = page.get_text("text").strip()
            meaningful_text = _meaningful_pdf_text(page, raw_text)
            has_images = bool(page.get_images(full=True))
            has_graphics = bool(page.get_drawings() or page.first_annot)
            has_visual_content = has_images or has_graphics

            if meaningful_text:
                mixed = has_visual_content
                if mixed:
                    warnings.append(
                        f"Page {page_number} has meaningful PDF text plus graphics or "
                        "annotations; verify the original for content not represented "
                        "in the text layer."
                    )
                segments.append(
                    TextSegment(
                        text=meaningful_text,
                        page_number=page_number,
                        source="pdf_text",
                        needs_review=mixed,
                    )
                )
                continue

            if not has_visual_content:
                segments.append(
                    TextSegment(
                        text="",
                        page_number=page_number,
                        source="pdf_text",
                        needs_review=True,
                    )
                )
                warnings.append(
                    f"Page {page_number} contains no meaningful text or visible "
                    "content; check the original."
                )
                continue

            if raw_text:
                warnings.append(
                    f"Page {page_number} contains only metadata or low-quality PDF "
                    "text; page graphics were routed to OCR."
                )
            pixmap = page.get_pixmap(matrix=fitz.Matrix(2, 2), alpha=False)
            with Image.open(BytesIO(pixmap.tobytes("png"))) as image:
                image.load()
                page_segments = recognize_page(
                    image,
                    recognizer,
                    page_number=page_number,
                    low_confidence_threshold=low_confidence_threshold,
                )
            segments.extend(page_segments)
            if any(not segment.text.strip() for segment in page_segments):
                warnings.append(
                    f"Page {page_number} has no readable OCR text; manual review is required."
                )
            elif any(segment.needs_review for segment in page_segments):
                warnings.append(
                    f"Page {page_number} contains low-confidence OCR; manual review is required."
                )

    return ExtractedDocument(tuple(segments), tuple(warnings))


def _extract_docx(content: bytes) -> ExtractedDocument:
    try:
        from docx import Document
        from docx.opc.exceptions import PackageNotFoundError
    except ImportError as error:
        raise RuntimeError("DOCX extraction requires python-docx.") from error

    try:
        document = Document(BytesIO(content))
        with ZipFile(BytesIO(content)) as package:
            has_embedded_images = any(
                name.startswith("word/media/") and not name.endswith("/")
                for name in package.namelist()
            )
    except (BadZipFile, PackageNotFoundError, OSError, ValueError) as error:
        raise DocumentRejected(
            "DOCX file could not be decoded; no answer was inferred."
        ) from error
    paragraphs = [paragraph.text.strip() for paragraph in document.paragraphs]
    paragraphs.extend(
        cell.text.strip()
        for table in document.tables
        for row in table.rows
        for cell in row.cells
    )
    text = "\n".join(value for value in paragraphs if value)
    warnings = (
        ("DOCX contains embedded images that were not OCR processed; check the original.",)
        if has_embedded_images
        else ()
    )
    if not text:
        return ExtractedDocument(
            (),
            warnings
            + ("DOCX contains no readable paragraph or table text; check the original.",),
        )
    return ExtractedDocument(
        (
            TextSegment(
                text=text,
                page_number=None,
                source="docx_text",
                needs_review=has_embedded_images,
            ),
        ),
        warnings,
    )


def extract_document(
    filename: str,
    content: bytes,
    recognizer: OCRRecognizer,
    *,
    max_pages: int = 30,
    low_confidence_threshold: float = 0.6,
) -> ExtractedDocument:
    extension = PurePath(filename.replace("\\", "/")).suffix.lower()
    if extension in {".jpg", ".jpeg", ".png"}:
        try:
            image = Image.open(BytesIO(content))
            segments = recognize_page(
                image,
                recognizer,
                page_number=1,
                low_confidence_threshold=low_confidence_threshold,
            )
        except (OSError, ValueError) as error:
            raise DocumentRejected("Image file could not be decoded.") from error
        warnings = ("Image contains low-confidence OCR.",) if any(
            segment.needs_review for segment in segments
        ) else ()
        return ExtractedDocument(segments, warnings)
    if extension == ".pdf":
        return _extract_pdf(
            content,
            recognizer,
            max_pages=max_pages,
            low_confidence_threshold=low_confidence_threshold,
        )
    if extension == ".docx":
        return _extract_docx(content)
    if extension == ".doc":
        raise DocumentRejected(
            "Legacy .doc documents are not supported for automated extraction; "
            "please convert the file to .docx or PDF."
        )
    raise DocumentRejected("Unsupported document extension.")


def extract_submission(
    submission_text: str | None,
    files: list[tuple[str, bytes]],
    recognizer: OCRRecognizer,
    *,
    max_pages: int = 30,
    max_total_bytes: int = 30 * 1024 * 1024,
    low_confidence_threshold: float = 0.6,
) -> ExtractedDocument:
    if sum(len(content) for _, content in files) > max_total_bytes:
        raise DocumentRejected("Submission files exceed the configured processing limit.")

    segments: list[TextSegment] = []
    warnings: list[str] = []
    if submission_text and submission_text.strip():
        segments.append(
            TextSegment(
                text=submission_text.strip(),
                page_number=None,
                source="typed_submission",
            )
        )
    pages_used = 0
    for filename, content in files:
        remaining_pages = max_pages - pages_used
        if remaining_pages <= 0:
            raise DocumentRejected(f"Submission has more than the configured {max_pages} pages.")
        extracted = extract_document(
            filename,
            content,
            recognizer,
            max_pages=remaining_pages,
            low_confidence_threshold=low_confidence_threshold,
        )
        segments.extend(
            replace(
                segment,
                page_number=(
                    segment.page_number + pages_used
                    if segment.page_number is not None
                    else None
                ),
            )
            for segment in extracted.segments
        )
        warnings.extend(extracted.warnings)
        if PurePath(filename.replace('\\', '/')).suffix.lower() == '.pdf':
            import fitz
            with fitz.open(stream=content, filetype='pdf') as pdf:
                pages_used += pdf.page_count
        else:
            pages_used += max((segment.page_number or 1 for segment in extracted.segments), default=1)
    return ExtractedDocument(tuple(segments), tuple(warnings))
