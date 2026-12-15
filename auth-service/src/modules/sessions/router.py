from typing import Annotated

from fastapi import APIRouter, Depends, Request
from shared.oidc import Principal
from src.infrastructure.db_manager import DBManager
from src.modules.users.schemas import Account
from .service import SessionService

router = APIRouter()


async def service(request: Request):
    async with DBManager(request.app.state.factory) as db:
        yield SessionService(db, request.app.state.cache)


Sessions = Annotated[SessionService, Depends(service)]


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
