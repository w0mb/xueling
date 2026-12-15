from typing import Annotated
from uuid import UUID

import httpx
from fastapi import Depends, Request

from shared.core import Unauthorized, Unavailable, ServiceError
from shared.oidc import Principal


async def current_user(request: Request, identity: Principal):
    state = request.app.state
    try:
        response = await state.http.get(
            state.settings.auth_url + "/internal/session",
            headers={"Authorization": request.headers["authorization"]},
        )
        if response.status_code == 403:
            raise ServiceError(403, "account_blocked")
        if response.status_code == 401:
            raise Unauthorized()
        response.raise_for_status()
        return str(UUID(str(response.json()["user_id"])))
    except (httpx.HTTPError, KeyError, ValueError, TypeError) as exc:
        raise Unavailable() from exc


UserIdDep = Annotated[str, Depends(current_user)]
