FROM python:3.12-slim

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app ./app

ENV PINATOR_ENV=production \
    DATABASE_PATH=/data/pinator.db \
    PORT=8000 \
    PYTHONUNBUFFERED=1

RUN mkdir -p /data
EXPOSE 8000

CMD ["sh", "-c", "uvicorn app.main:create_app --factory --host 0.0.0.0 --port ${PORT:-8000}"]
