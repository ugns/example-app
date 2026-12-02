FROM docker.io/library/python:3.14.10-slim-trixie@sha256:f57c4c23b985d95deea5bc5249e2f9c8a512b4cc9d5d3fd31900cbd2f5f0a604 AS base

FROM base AS build
# renovate: datasource=pypi depName=uv
ARG UV_VERSION=0.13.12
WORKDIR /opt/example-app
COPY pyproject.toml uv.lock ./
RUN python -m pip install --no-cache-dir "uv==$UV_VERSION" \
    && uv sync --locked --no-dev --no-install-project --no-managed-python --no-build --no-cache

FROM base AS runtime
ARG APP_VERSION=0.0.0-dev
ARG VCS_REF=unknown
LABEL org.opencontainers.image.title="example-app" \
      org.opencontainers.image.description="Minimal persistent HTTP counter" \
      org.opencontainers.image.source="https://github.com/ugns/example-app" \
      org.opencontainers.image.licenses="Apache-2.0" \
      org.opencontainers.image.version="$APP_VERSION" \
      org.opencontainers.image.revision="$VCS_REF"

ENV APP_VERSION=$APP_VERSION \
    APP_DATA_DIR=/var/lib/example-app \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH="/opt/example-app/.venv/bin:$PATH"

RUN groupadd --gid 10001 example-app \
    && useradd --uid 10001 --gid 10001 --no-create-home --home-dir /nonexistent --shell /usr/sbin/nologin example-app \
    && install -d -m 0750 -o 10001 -g 10001 /var/lib/example-app /run/example-app
WORKDIR /opt/example-app
COPY --from=build /opt/example-app/.venv ./.venv
COPY app.py ./
COPY LICENSE ./
USER 10001:10001
EXPOSE 8080
STOPSIGNAL SIGTERM
HEALTHCHECK --interval=30s --timeout=10s --start-period=10s --retries=3 CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/health', timeout=8).close()"]
CMD ["gunicorn", "--bind", "0.0.0.0:8080", "--workers", "1", "--worker-tmp-dir", "/run/example-app", "--graceful-timeout", "25", "--access-logfile", "-", "--error-logfile", "-", "app:create_app()"]
