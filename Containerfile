FROM docker.io/library/python@sha256:f3c13909edec21adff2ae88e171c0af453ba392f40a7ce914147a30dafe7b9ed AS base
# Python base tag: 3.14.11-slim-trixie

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
CMD ["gunicorn", "--bind", "0.0.0.0:8080", "--workers", "1", "--no-control-socket", "--worker-tmp-dir", "/run/example-app", "--graceful-timeout", "25", "--access-logfile", "-", "--error-logfile", "-", "app:create_app()"]
