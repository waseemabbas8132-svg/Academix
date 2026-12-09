from types import SimpleNamespace

import pytest

from app.database import session


def test_configured_database_failure_does_not_fall_back_to_sqlite(monkeypatch):
    database_url = "postgresql+psycopg://db-host/academix_test"
    created_urls = []

    class UnavailableEngine:
        def connect(self):
            raise OSError("database unavailable")

    def create_engine(url, **_kwargs):
        created_urls.append(url)
        return UnavailableEngine()

    monkeypatch.setattr(
        session,
        "get_settings",
        lambda: SimpleNamespace(database_url=database_url),
    )
    monkeypatch.setattr(session, "create_engine", create_engine)

    with pytest.raises(OSError, match="database unavailable"):
        session._build_engine()

    assert created_urls == [database_url]
