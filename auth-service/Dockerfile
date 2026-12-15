FROM python:3.13-slim
WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
COPY shared/requirements.txt /tmp/shared.txt
COPY auth-service/requirements.txt .
RUN pip install --no-cache-dir -r /tmp/shared.txt -r requirements.txt
COPY shared shared
COPY auth-service/src src
COPY auth-service/alembic.ini .
COPY auth-service/alembic alembic
RUN mkdir -p /var/lib/xueling && chown 10001:10001 /var/lib/xueling
USER 10001:10001
CMD ["uvicorn", "src.main:app", "--host", "0.0.0.0", "--port", "8000", "--no-access-log"]
