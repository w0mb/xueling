from typing import Annotated

from fastapi import Depends, Request

from src.infrastructure.db_manager import DBManager


async def get_db(request: Request):
    async with DBManager(request.app.state.session_factory) as db:
        yield db


DBDep = Annotated[DBManager, Depends(get_db)]
