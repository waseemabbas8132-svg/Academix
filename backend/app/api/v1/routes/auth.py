import re

from fastapi import APIRouter, Depends, HTTPException, Query, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from jose import JWTError, jwt
from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.security import create_access_token, hash_password, verify_password
from app.database.session import get_db
from app.models.user import User

router = APIRouter()
bearer_scheme = HTTPBearer()


class LoginRequest(BaseModel):
    email: str
    password: str


class RegisterRequest(BaseModel):
    full_name: str
    email: str
    password: str
    password_confirmation: str
    role: str


class UserPublic(BaseModel):
    id: str
    name: str
    email: str
    role: str


class LoginResponse(BaseModel):
    token: str
    user: UserPublic


def _current_user_from_token(
    credentials: HTTPAuthorizationCredentials = Depends(bearer_scheme),
    db: Session = Depends(get_db),
) -> UserPublic:
    settings = get_settings()
    unauthorized = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Invalid or expired access token.",
        headers={"WWW-Authenticate": "Bearer"},
    )
    try:
        payload = jwt.decode(
            credentials.credentials,
            settings.secret_key,
            algorithms=[settings.jwt_algorithm],
        )
    except JWTError as error:
        raise unauthorized from error

    email = payload.get("sub")
    role = payload.get("role")
    if not isinstance(email, str) or not email:
        raise unauthorized
    if not isinstance(role, str) or role not in {"teacher", "student"}:
        raise unauthorized

    user = db.scalar(select(User).where(User.email == email.lower()))
    if user is None or user.role != role:
        raise unauthorized
    return UserPublic(id=user.id, name=user.full_name, email=user.email, role=user.role)


def require_role(role: str):
    def _require_role(
        current_user: UserPublic = Depends(_current_user_from_token),
    ) -> UserPublic:
        if current_user.role != role:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=f"This endpoint requires the {role} role.",
            )
        return current_user

    return _require_role


@router.post("/auth/register", response_model=LoginResponse, status_code=status.HTTP_201_CREATED)
def register_user(payload: RegisterRequest, db: Session = Depends(get_db)) -> LoginResponse:
    full_name = payload.full_name.strip()
    email = payload.email.strip().lower()
    role = payload.role.strip().lower()
    if len(full_name) < 2:
        raise HTTPException(status_code=422, detail="Full name must contain at least 2 characters.")
    if not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", email):
        raise HTTPException(status_code=422, detail="Enter a valid email address.")
    if role not in {"teacher", "student"}:
        raise HTTPException(status_code=422, detail="Role must be teacher or student.")
    if len(payload.password) < 8 or len(payload.password) > 128:
        raise HTTPException(status_code=422, detail="Password must contain 8 to 128 characters.")
    if payload.password != payload.password_confirmation:
        raise HTTPException(status_code=422, detail="Password confirmation does not match.")
    if db.scalar(select(User).where(User.email == email)) is not None:
        raise HTTPException(status_code=409, detail="An account with this email already exists.")

    user = User(
        full_name=full_name,
        email=email,
        password_hash=hash_password(payload.password),
        role=role,
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    token = create_access_token(subject=user.email, role=user.role)
    public = UserPublic(id=user.id, name=user.full_name, email=user.email, role=user.role)
    return LoginResponse(token=token, user=public)


@router.post("/auth/login", response_model=LoginResponse)
def login_user(payload: LoginRequest, db: Session = Depends(get_db)) -> LoginResponse:
    email = payload.email.strip().lower()
    user = db.scalar(select(User).where(User.email == email))
    if user is not None and verify_password(payload.password, user.password_hash):
        token = create_access_token(subject=user.email, role=user.role)
        public = UserPublic(id=user.id, name=user.full_name, email=user.email, role=user.role)
        return LoginResponse(token=token, user=public)
    raise HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Invalid email or password.",
    )


@router.get("/auth/me", response_model=UserPublic)
def get_current_user(
    current_user: UserPublic = Depends(_current_user_from_token),
) -> UserPublic:
    return current_user


@router.get("/teacher/dashboard")
def teacher_dashboard(
    current_user: UserPublic = Depends(require_role("teacher")),
    db: Session = Depends(get_db),
    offset: int = Query(0, ge=0),
    limit: int = Query(25, ge=1, le=100),
    timezone_offset_minutes: int = Query(0, ge=-840, le=840),
) -> dict:
    from app.services.dashboard import dashboard
    return dashboard(db, current_user, offset, limit, timezone_offset_minutes)


@router.get("/student/dashboard")
def student_dashboard(
    current_user: UserPublic = Depends(require_role("student")),
    db: Session = Depends(get_db),
    offset: int = Query(0, ge=0),
    limit: int = Query(25, ge=1, le=100),
    timezone_offset_minutes: int = Query(0, ge=-840, le=840),
) -> dict:
    from app.services.dashboard import dashboard
    return dashboard(db, current_user, offset, limit, timezone_offset_minutes)
