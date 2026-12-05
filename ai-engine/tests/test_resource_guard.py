import pytest
from PIL import Image

from academix_ai import resource_guard
from academix_ai.contracts import QuestionInput
from academix_ai.resource_guard import InferenceMemoryError
from evaluation.answer_evaluator import OllamaAnswerEvaluator
from preprocessing.handwritten_ocr import TrOCRHandwritingRecognizer


def test_inference_memory_guard_blocks_below_documented_headroom(monkeypatch):
    monkeypatch.setattr(
        resource_guard,
        "available_physical_memory_bytes",
        lambda: resource_guard.MINIMUM_FREE_MEMORY_BYTES - 1,
    )

    with pytest.raises(InferenceMemoryError, match="No inference was started"):
        resource_guard.ensure_inference_memory("TrOCR")


def test_inference_memory_guard_allows_documented_headroom(monkeypatch):
    monkeypatch.setattr(
        resource_guard,
        "available_physical_memory_bytes",
        lambda: resource_guard.MINIMUM_FREE_MEMORY_BYTES,
    )

    resource_guard.ensure_inference_memory("Ollama evaluation")


def test_trocr_checks_memory_before_loading_dependencies(monkeypatch):
    def block(stage):
        raise InferenceMemoryError(f"blocked {stage}")

    monkeypatch.setattr("preprocessing.handwritten_ocr.ensure_inference_memory", block)
    recognizer = TrOCRHandwritingRecognizer(local_files_only=True)

    with pytest.raises(InferenceMemoryError, match="blocked TrOCR"):
        _ = recognizer._loaded

    assert "_loaded" not in recognizer.__dict__


def test_ollama_checks_memory_before_sending_a_model_request(monkeypatch):
    from unittest.mock import patch

    def block(stage):
        raise InferenceMemoryError(f"blocked {stage}")

    monkeypatch.setattr("evaluation.answer_evaluator.ensure_inference_memory", block)
    evaluator = OllamaAnswerEvaluator()
    question = QuestionInput("q1", "Explain the concept.", 5, model_answer="A reference.")

    with patch("httpx.post") as post:
        with pytest.raises(InferenceMemoryError, match="blocked Ollama evaluation"):
            evaluator.evaluate(question, "A supported answer.")

    post.assert_not_called()


def test_trocr_places_model_and_pixels_on_available_cuda_device(monkeypatch):
    import sys
    from contextlib import nullcontext
    from types import ModuleType, SimpleNamespace

    calls = []

    class Pixels:
        def to(self, device):
            calls.append(("pixels", device))
            return self

    class Processor:
        @classmethod
        def from_pretrained(cls, *_args, **_kwargs):
            return cls()

        def __call__(self, *, images, return_tensors):
            assert images.mode == "RGB"
            assert return_tensors == "pt"
            return SimpleNamespace(pixel_values=Pixels())

        def batch_decode(self, _sequences, *, skip_special_tokens):
            assert skip_special_tokens
            return ["recognized text"]

    class Model:
        @classmethod
        def from_pretrained(cls, *_args, **_kwargs):
            return cls()

        def to(self, device):
            calls.append(("model", device))
            return self

        def eval(self):
            return self

        def generate(self, _pixels, **_kwargs):
            return SimpleNamespace(sequences=[], scores=())

    fake_torch = ModuleType("torch")
    fake_torch.cuda = SimpleNamespace(is_available=lambda: True)
    fake_torch.device = lambda device: device
    fake_torch.inference_mode = nullcontext
    fake_transformers = ModuleType("transformers")
    fake_transformers.TrOCRProcessor = Processor
    fake_transformers.VisionEncoderDecoderModel = Model
    monkeypatch.setitem(sys.modules, "torch", fake_torch)
    monkeypatch.setitem(sys.modules, "transformers", fake_transformers)
    monkeypatch.setattr(
        "preprocessing.handwritten_ocr.ensure_inference_memory",
        lambda _stage: None,
    )

    recognizer = TrOCRHandwritingRecognizer(local_files_only=True)
    result = recognizer.recognize(Image.new("RGB", (32, 32), "white"))

    assert result.text == "recognized text"
    assert calls == [("model", "cuda"), ("pixels", "cuda")]
    recognizer.close()
