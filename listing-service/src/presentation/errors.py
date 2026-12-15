import logging
from uuid import uuid4

from fastapi.responses import JSONResponse

from src.domain.exceptions import BookingConflict, Forbidden, InvalidStay, NotFound

STATUS = {NotFound: 404, Forbidden: 403, BookingConflict: 409, InvalidStay: 422}


def error_response(request, status, code):
    request_id = request.headers.get("x-request-id") or uuid4().hex
    # Flutter still reads detail.
    return JSONResponse(status_code=status, content={
        "detail": code, "code": code, "message": code.replace("_", " "),
        "details": {}, "request_id": request_id,
    })


async def domain_error(request, exc):
    return error_response(request, STATUS[type(exc)], str(exc))


async def database_error(request, exc):
    logging.error("Database failure: %s", type(exc).__name__)
    return error_response(request, 503, "database_unavailable")
