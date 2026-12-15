from hashlib import sha256
from re import fullmatch
from typing import Annotated

from fastapi import Depends, HTTPException, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from src.infrastructure.db_manager import DBManager

bearer = HTTPBearer(auto_error=False)


def identity(auth: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer)]):
    if not auth or not fullmatch(r"[a-f0-9]{64}", auth.credentials):
        raise HTTPException(401, "device_key_required")
    return sha256(auth.credentials.encode()).hexdigest()


async def get_db(request: Request):
    async with DBManager(request.app.state.session_factory) as db:
        yield db


DBDep = Annotated[DBManager, Depends(get_db)]
UserDep = Annotated[str, Depends(identity)]
