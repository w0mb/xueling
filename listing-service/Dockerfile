FROM python:3.13-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 LISTINGS_DB=/data/listings.db
WORKDIR /app
COPY listing-service/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt && mkdir /data && chown 10001:10001 /data
COPY shared shared
COPY listing-service/main.py listing-service/models.py listing-service/alembic.ini ./
COPY listing-service/migrations migrations
COPY listing-service/src src
USER 10001:10001
CMD ["sh", "-ec", "alembic upgrade head && exec uvicorn main:app --host 0.0.0.0 --port 8000"]
