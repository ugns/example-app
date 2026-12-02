# example-app

Minimal containerized Python application accompanying
[Infrastructure as Code Without the Overengineering](https://www.linkedin.com/pulse/infrastructure-code-without-overengineering-jeremy-t-bouse-ccc-euq3e).

This educational workload illustrates independent application packaging, persistence,
health and controlled upgrades. It is not a product and has no authentication;
do not expose it to unrestricted public traffic.

## Local development

Use Python 3.14 and [uv](https://docs.astral.sh/uv/). Install the locked dependencies:

```sh
uv sync --locked
uv run --locked ruff check .
uv run --locked ruff format --check .
uv run --locked pytest
```

Run Gunicorn locally:

```sh
mkdir -p .local-data
APP_DATA_DIR="$PWD/.local-data" uv run --locked gunicorn --bind 127.0.0.1:8080 'app:create_app()'
```

In another terminal:

```sh
curl -fsS http://127.0.0.1:8080/
curl -fsS http://127.0.0.1:8080/health
curl -fsS http://127.0.0.1:8080/counter
curl -fsS -X POST http://127.0.0.1:8080/counter
```

Restart Gunicorn with the same data directory and check the counter again.
SQLite initializes a singleton counter without resetting existing state. Each
increment is an atomic SQL update; concurrent requests use independent connections.
A bounded five-second SQLite busy timeout limits lock waits. Database errors return
HTTP 503 without disclosing diagnostics to clients. The health check exercises an
actual SQLite journal write and rolls it back; it never commits a counter change.
An existing database with a missing or invalid counter row fails startup rather
than silently resetting persisted data.

The deployment defaults are TCP 8080 (configured by the server) and
`/var/lib/example-app/counter.db`. Provision the writable data directory before
starting; SQLite needs directory write access for its journal. APP_DATA_DIR overrides
the directory for local development. APP_VERSION is the runtime release identifier,
defaulting to 0.0.0-dev; the project metadata version is a non-release placeholder
because this application is not distributed as a Python package.

The dependency declaration is pyproject.toml; uv.lock records resolved versions and
artifact hashes. Update dependencies through Renovate or regenerate with uv lock
and review the resulting diff. CI installs with --locked.

Container packaging and published releases are forthcoming. Host deployment
configuration belongs in [example-infrastructure](https://github.com/ugns/example-infrastructure).

See [CONTRIBUTING.md](CONTRIBUTING.md) for contributions and use GitHub Issues to
report problems. Licensed under Apache-2.0.
