from __future__ import annotations

import time
from urllib.parse import urlparse

import httpx
from academix_ai.remote_contracts import RemoteEvaluationRequest, RemoteEvaluationResponse
from pydantic import ValidationError

from app.core.config import Settings, get_settings


class RemoteAIError(RuntimeError):
    pass


class RemoteAIProtocolError(RemoteAIError):
    pass


class RemoteAIClient:
    def __init__(
        self,
        settings: Settings | None = None,
        *,
        transport: httpx.BaseTransport | None = None,
    ) -> None:
        self.settings = settings or get_settings()
        self.base_url = self.settings.remote_ai_base_url.rstrip("/")
        self.token = self.settings.remote_ai_api_token.strip()
        self.timeout = httpx.Timeout(self.settings.remote_ai_timeout_seconds)
        self.transport = transport
        parsed = urlparse(self.base_url)
        local_http = parsed.scheme == "http" and parsed.hostname in {
            "localhost",
            "127.0.0.1",
            "::1",
        }
        if not self.settings.remote_ai_enabled:
            raise RemoteAIError("Remote AI integration is disabled.")
        if (
            not self.base_url
            or parsed.scheme not in {"https", "http"}
            or not parsed.hostname
            or parsed.username is not None
            or parsed.password is not None
            or parsed.query
            or parsed.fragment
        ):
            raise RemoteAIError("Remote AI base URL is not configured.")
        if parsed.scheme != "https" and not local_http:
            raise RemoteAIError("Remote AI endpoints must use HTTPS except on loopback.")
        if len(self.token) < 32:
            raise RemoteAIError("Remote AI API token must contain at least 32 characters.")

    def health(self) -> dict[str, str]:
        response = self._request("GET", "/health")
        try:
            payload = response.json()
        except ValueError as error:
            raise RemoteAIProtocolError("Remote AI health response was not valid JSON.") from error
        if not isinstance(payload, dict) or payload.get("status") != "ok":
            raise RemoteAIProtocolError("Remote AI worker did not report healthy.")
        if not isinstance(payload.get("worker_version"), str):
            raise RemoteAIProtocolError("Remote AI health response is missing worker version.")
        return payload

    def evaluate(
        self,
        request: RemoteEvaluationRequest,
        *,
        files: list[tuple[str, str, bytes]],
        idempotency_key: str,
    ) -> RemoteEvaluationResponse:
        if not idempotency_key or len(idempotency_key) > 128:
            raise ValueError("A valid evaluation idempotency key is required.")
        if len(files) > 10 or sum(len(content) for _, _, content in files) > 30 * 1024 * 1024:
            raise RemoteAIError("Evaluation uploads exceed configured processing limits.")
        response = self._request(
            "POST",
            "/v1/evaluate",
            headers={"Idempotency-Key": idempotency_key},
            data={"metadata": request.model_dump_json()},
            files=[
                ("files", (filename, content, content_type))
                for filename, content_type, content in files
            ],
        )
        try:
            return RemoteEvaluationResponse.model_validate(response.json())
        except (ValueError, ValidationError) as error:
            raise RemoteAIProtocolError(
                "Remote AI evaluation response failed JSON/schema validation."
            ) from error

    def _request(
        self,
        method: str,
        path: str,
        *,
        headers: dict[str, str] | None = None,
        data: dict[str, str] | None = None,
        files: list[tuple[str, tuple[str, bytes, str]]] | None = None,
    ) -> httpx.Response:
        request_headers = dict(headers or {})
        request_headers["Authorization"] = f"Bearer {self.token}"
        last_error: Exception | None = None
        for attempt in range(3):
            try:
                with httpx.Client(
                    timeout=self.timeout,
                    transport=self.transport,
                    follow_redirects=False,
                ) as client:
                    response = client.request(
                        method,
                        f"{self.base_url}{path}",
                        headers=request_headers,
                        data=data,
                        files=files,
                    )
                if response.status_code >= 500 and attempt < 2:
                    time.sleep(0.1 * (attempt + 1))
                    continue
                response.raise_for_status()
                return response
            except httpx.TransportError as error:
                last_error = error
                if attempt < 2:
                    time.sleep(0.1 * (attempt + 1))
                    continue
                break
            except httpx.HTTPStatusError as error:
                if error.response.status_code >= 500 and attempt < 2:
                    time.sleep(0.1 * (attempt + 1))
                    continue
                raise RemoteAIError(
                    f"Remote AI request failed with HTTP {error.response.status_code}."
                ) from error
        raise RemoteAIError(
            "Remote AI request timed out or the worker was unavailable."
        ) from last_error
