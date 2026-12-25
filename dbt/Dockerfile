FROM python:3.12-slim

ENV PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    DBT_SEND_ANONYMOUS_USAGE_STATS=False

WORKDIR /app
COPY requirements.txt .
RUN pip install -r requirements.txt

COPY . .

# Cloud Run authenticates as sa-dbt through the metadata server (target prod = plain oauth).
ENTRYPOINT ["dbt"]
CMD ["build", "--target", "prod", "--profiles-dir", "."]
