from typing import Annotated

from fastapi import APIRouter, Depends, Request, Response
from pydantic import BaseModel, Field, SecretStr, StringConstraints
from shared.oidc import Principal
from src.infrastructure.db_manager import DBManager
from src.modules.users.schemas import Account
from .service import SessionService

router = APIRouter()


async def service(request: Request):
    async with DBManager(request.app.state.factory) as db:
        yield SessionService(db, request.app.state.cache)


Sessions = Annotated[SessionService, Depends(service)]


class Credentials(BaseModel):
    email: Annotated[str, StringConstraints(strip_whitespace=True, to_lower=True,
                                           max_length=254, pattern=r"^[^@\s]+@[^@\s]+\.[^@\s]+$")]
    password: SecretStr = Field(min_length=8, max_length=128)


class GoogleLogin(BaseModel):
    id_token: SecretStr = Field(min_length=1, max_length=16384)


class Refresh(BaseModel):
    refresh_token: SecretStr = Field(min_length=1, max_length=8192)


@router.get("/internal/jwks", include_in_schema=False)
async def keys(request: Request):
    return request.app.state.native.jwks()


@router.get("/auth/config")
async def config(request: Request):
    return {"google_client_id": request.app.state.native.google_id}


async def start_session(request, response, sessions, identity):
    await sessions.login(identity, request.state.request_id)
    response.headers["Cache-Control"] = "no-store"
    return request.app.state.native.issue(identity)


@router.post("/auth/register", status_code=201)
async def register(data: Credentials, request: Request, response: Response, sessions: Sessions):
    identity = await request.app.state.native.password(
        data.email, data.password.get_secret_value(), True, sessions.db)
    return await start_session(request, response, sessions, identity)


@router.post("/auth/login")
async def password_login(data: Credentials, request: Request, response: Response, sessions: Sessions):
    identity = await request.app.state.native.password(
        data.email, data.password.get_secret_value(), False, sessions.db)
    return await start_session(request, response, sessions, identity)


@router.post("/auth/google")
async def google(data: GoogleLogin, request: Request, response: Response, sessions: Sessions):
    identity = await request.app.state.native.google(data.id_token.get_secret_value())
    return await start_session(request, response, sessions, identity)


@router.post("/auth/refresh")
async def refresh(data: Refresh, request: Request, response: Response, sessions: Sessions):
    native = request.app.state.native
    identity = native.refresh_identity(data.refresh_token.get_secret_value())
    await sessions.current(identity)
    response.headers["Cache-Control"] = "no-store"
    return native.issue(identity, refresh=False)


@router.post("/auth/session", response_model=Account)
async def login(request: Request, identity: Principal, sessions: Sessions):
    return await sessions.login(identity, request.state.request_id)


@router.get("/auth/me", response_model=Account)
async def me(identity: Principal, sessions: Sessions):
    return await sessions.current(identity, use_cache=True)


@router.get("/internal/session", response_model=Account, include_in_schema=False)
async def resolve(identity: Principal, sessions: Sessions):
    return await sessions.current(identity)


@router.delete("/auth/session", status_code=204)
async def logout(identity: Principal, sessions: Sessions):
    await sessions.logout(identity)
