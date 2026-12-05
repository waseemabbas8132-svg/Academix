# Real DAA Assignment OCR Test

**Checked:** 30 November 2026  
**Input:** `test-data/243742_DAA_Assignment.pdf`  
**Result:** **PDF routing fixed and OCR inputs prepared; TrOCR inference remains blocked.**

## Safety result

The latest TrOCR preflight measured **5.18 GiB of available physical RAM**.
The configured minimum remains **8 GiB**. It raised:

> Insufficient free physical memory for TrOCR: 5.18 GiB available; at least
> 8 GiB is required. No inference was started.

The guard was not bypassed. TrOCR was not loaded, and no OCR inference was
attempted. The PDF pages were rendered for later inference without loading
model weights. Consequently, there is no actual OCR output, OCR-process RAM
measurement, confidence score, or symbol/handwriting assessment to report.
No Qwen request or grade was made.

## Input and pipeline inspection

- The specified file exists, is **2,316,298 bytes**, and was not modified.
- PyMuPDF confirmed **12 pages**, each A4-sized, with **2 embedded images per
  page**. This is consistent with the supplied description of a scanned PDF.
- Source SHA-256:
  `9f0ad00bcbb30f9d5e2a6d92abc85e273aa56bee2fe032b199791097ae1c2df6`.
- Each page's extractable PDF text is only `CamScanner`. That is PDF text-layer
  content, not recognized handwriting and must not be presented as OCR output.
- The previous `_extract_pdf` implementation treated any non-empty text
  layer as readable content and skipped OCR. This was the root cause for the
  CamScanner-only pages.
- [`text_extractor.py`](./ai-engine/preprocessing/text_extractor.py) now
  filters scanner/page metadata, evaluates text quality and image coverage,
  and routes each page independently. Meaningful digital text is extracted;
  image-backed pages without meaningful text are routed to OCR. Each page
  produces either PDF text or OCR output, not both.

## Prepared OCR inputs

The no-model routing pass classified **all 12 pages** for OCR. They were
rendered sequentially at **1190 × 1684 pixels** and saved as:

- [`page_001.png`](./test-data/243742_DAA_Assignment_ocr_pages/page_001.png)
  through [`page_012.png`](./test-data/243742_DAA_Assignment_ocr_pages/page_012.png)
- Queue manifest:
  [`ocr_queue.json`](./test-data/243742_DAA_Assignment_ocr_pages/ocr_queue.json)

The manifest records the original page numbers, image paths, source PDF hash,
and pending TrOCR status. Available RAM during preparation was 5.07 GiB; the
subsequent preflight was 5.18 GiB. These files are rendered source pages, not
OCR output.

## Results

| Item | Observed result |
|---|---|
| Page count inspected | 12 |
| PDF text layer | `CamScanner` on each page |
| TrOCR model loaded | No |
| OCR routing | Pages 1–12 queued and rendered for later OCR |
| OCR inference | Not run; blocked by the 8 GiB RAM preflight |
| Pages with actual OCR output | None |
| OCR text file saved | None; no genuine OCR output exists to save |
| Equations/symbols and uncertain handwriting | Not assessed; there is no OCR output |
| Qwen grading | Not run; no grading requested |
| Database records | Not accessed or changed |
| Original PDF | Preserved |

## Tests

The complete AI-engine suite passed: **151 passed**. Focused routing tests
cover CamScanner/watermark text, embedded handwritten images, digital-only
pages, mixed pages, original page numbering, and empty/unreadable pages. These
are controlled fixtures using mocked OCR; they do not represent real model
inference on this assignment.

## Next steps

1. Make at least **8 GiB of physical RAM available** and rerun the TrOCR
   preflight; do not lower or bypass the configured guard.
2. Process the queued PNGs sequentially with the existing TrOCR model, save
   only actual OCR output with original page numbers, and flag
   uncertain/unreadable content for human review.
3. Do not start Qwen grading until the assignment questions and teacher rubric
   have been confirmed.
