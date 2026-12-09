from collections.abc import Generator

from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool
from fastapi.testclient import TestClient
import pytest

from app.database.base import Base
from app.core.security import hash_password
from app.database.session import get_db
from app.main import app
from app.models import AcademicClass, Announcement, ClassMembership  # noqa: F401
from app.models.user import User
from app.services.file_storage import LocalFileStorage, get_file_storage

TEST_PASSWORD = "backend-test-only-password"
TEST_TEACHER_EMAIL = "teacher@example.test"
TEST_STUDENT_EMAIL = "student@example.test"

test_engine = create_engine(
    "sqlite://",
    connect_args={"check_same_thread": False},
    poolclass=StaticPool,
)
TestSessionLocal = sessionmaker(bind=test_engine, autoflush=False, autocommit=False)


def override_get_db() -> Generator[Session, None, None]:
    with TestSessionLocal() as session:
        yield session


app.dependency_overrides[get_db] = override_get_db


def ensure_test_user(email: str, role: str) -> str:
    if role not in {"teacher", "student"}:
        raise ValueError(f"Unsupported test user role: {role}")

    normalized_email = email.strip().lower()
    with TestSessionLocal() as db:
        user = db.query(User).filter(User.email == normalized_email).one_or_none()
        if user is not None:
            if user.role != role:
                raise AssertionError(
                    f"Test user {normalized_email} has role {user.role}, expected {role}."
                )
            return user.id

        user = User(
            full_name="Backend Test User",
            email=normalized_email,
            password_hash=hash_password(TEST_PASSWORD),
            role=role,
        )
        db.add(user)
        db.commit()
        db.refresh(user)
        return user.id


def login_test_user(client: TestClient, email: str, role: str) -> str:
    expected_user_id = ensure_test_user(email, role)
    response = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": TEST_PASSWORD},
    )
    assert response.status_code == 200, response.text
    result = response.json()
    assert result["user"]["id"] == expected_user_id
    assert result["user"]["role"] == role
    return result["token"]


@pytest.fixture(autouse=True)
def isolate_test_database():
    Base.metadata.drop_all(bind=test_engine)
    Base.metadata.create_all(bind=test_engine)
    ensure_test_user(TEST_TEACHER_EMAIL, "teacher")
    ensure_test_user(TEST_STUDENT_EMAIL, "student")


@pytest.fixture(scope="session", autouse=True)
def isolate_upload_storage(tmp_path_factory: pytest.TempPathFactory):
    storage = LocalFileStorage(tmp_path_factory.mktemp("academix-uploads"), 1024 * 1024)
    app.dependency_overrides[get_file_storage] = lambda: storage
    yield
    app.dependency_overrides.pop(get_file_storage, None)
