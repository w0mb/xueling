FROM python:3.13-slim
WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
COPY shared/requirements.txt /tmp/shared.txt
COPY profile-service/requirements.txt .
RUN pip install --no-cache-dir -r /tmp/shared.txt -r requirements.txt
COPY shared shared
COPY profile-service/src src
USER 10001:10001
CMD ["uvicorn", "src.main:app", "--host", "0.0.0.0", "--port", "8000", "--no-access-log"]
