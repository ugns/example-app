# example-app

[![CI](https://github.com/ugns/example-app/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ugns/example-app/actions/workflows/ci.yml)
[![Conventional Commits](https://github.com/ugns/example-app/actions/workflows/conventional-commits.yml/badge.svg?branch=main)](https://github.com/ugns/example-app/actions/workflows/conventional-commits.yml)
[![License: Apache-2.0](https://img.shields.io/badge/License-Apache--2.0-blue.svg)](LICENSE)

Minimal containerized Python application accompanying
[Infrastructure as Code Without the Overengineering](https://www.linkedin.com/pulse/infrastructure-code-without-overengineering-jeremy-t-bouse-ccc-euq3e).

This educational workload illustrates independent application packaging, persistence,
health and controlled upgrades. It is not a product and has no authentication;
do not expose it to unrestricted public traffic.

## About the example

The application repository owns the source, tests, container packaging and
versioned release artifacts. The companion
[example-infrastructure](https://github.com/ugns/example-infrastructure)
repository owns host deployment and operational configuration.

Two reference releases illustrate the application lifecycle:

| Release | Python | Purpose |
| --- | --- | --- |
| [v1.0.0](https://github.com/ugns/example-app/releases/tag/v1.0.0) | 3.14.11 | Initial persistent workload |
| [v1.1.0](https://github.com/ugns/example-app/releases/tag/v1.1.0) | 3.15.3 | Runtime modernization without an API or schema change |

Use the [release artifacts](https://github.com/ugns/example-app/releases)
for immutable OCI image references, SBOMs and verification metadata.
Historical releases are retained for the demonstration, not as separately
maintained security branches.

## HTTP API

| Method | Path | Purpose |
| --- | --- | --- |
| GET | `/` | Application name and release version |
| GET | `/health` | Database-aware health status |
| GET | `/counter` | Read the persistent counter |
| POST | `/counter` | Atomically increment the counter |

## Local development

Use Python 3.15 and [uv](https://docs.astral.sh/uv/). Install the locked dependencies:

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
and review the resulting diff. CI installs with `--locked`. The uv version is pinned consistently in CI and
the Containerfile; Renovate is configured to group updates to these two
declarations.

## Container usage

Build the OCI image with Podman:

```sh
sudo podman build --format oci -t localhost/example-app:dev .
sudo podman volume create app-data
sudo podman --runtime runc run -d --name example-app \
  --read-only --read-only-tmpfs=false \
  --cap-drop=ALL --security-opt=no-new-privileges \
  --tmpfs /run/example-app:rw,nosuid,nodev,noexec,size=1m,mode=0700,U \
  --health-cmd "python -c \"import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/health', timeout=8).close()\"" \
  --health-interval=30s --health-timeout=10s --health-retries=3 \
  -v app-data:/var/lib/example-app:U \
  -p 127.0.0.1:8080:8080 localhost/example-app:dev
```

The example deliberately uses rootful Podman with runc, but the application process runs
as UID/GID 10001:10001 with no capabilities. The root filesystem is read-only.
The named volume stores the database and its journals; Podman's :U option
adjusts the volume ownership to the container UID/GID. Use it only on a dedicated
application volume, not arbitrary shared host directories, since it recursively
changes ownership. Rootless execution uses different host UID mappings and
is not the reference configuration.

Use runc on the reference host and CI runner to avoid the reported crun/AppArmor 4
profile-stacking signal issue with no-new-privileges (see
https://github.com/podman-container-tools/container-libs/issues/805). This does
not disable AppArmor or add privileges. Install runc if it is not available.
Gunicorn's optional control socket is disabled; process management uses signals.

The application uses two explicitly provisioned writable mounts: the persistent data
directory and the ephemeral Gunicorn worker directory /run/example-app. The latter is a
tmpfs owned by the application UID/GID through Podman’s U mount option. Gunicorn receives SIGTERM directly, with
a 25-second graceful timeout; allow at least 35 seconds for container stop.

Verify the endpoints using the earlier curl examples, then run:

```sh
sudo podman healthcheck run example-app
sudo podman stop --time 35 example-app
sudo podman rm example-app
```

Repeat the run command with the same app-data volume and verify that the counter
retains its value. Do not delete the named volume unless data loss is intended.

The OCI image does not embed a Docker-specific HEALTHCHECK instruction; Podman
supplies the health command at runtime (Quadlet will own it in the infrastructure
repository). The base image uses a digest-only reference for Podman compatibility;
the adjacent tag comment is maintained with the digest by Renovate.
The base image is pinned to a multi-platform index digest, and runtime packages
are installed from uv.lock without development dependencies or source builds.
The build stage keeps uv out of the runtime image. CI verifies the base index
includes the tested architecture and performs a real rootful Podman build and
runtime test on amd64. Release validation additionally runs natively on arm64.
The reference release supports linux/amd64 and linux/arm64.

Run the disposable integration test from the repository root with
`sudo bash scripts/test-container.sh` (on either supported architecture). Published releases are produced by the Release workflow.

## Release and security policy

CI scans the actual built image, including installed Python runtime packages and OS packages, using Grype. High or critical vulnerabilities with available fixes block the build; unfixed findings are not a claim of safety. Release scans and SPDX SBOMs are retained as release assets. The release matrix enables amd64 and arm64. Each enabled architecture runs the same native runtime tests, vulnerability scan, and SBOM generation. The assembly job verifies the per-architecture artifacts and builds an OCI index without rebuilding images. The release workflow accepts only reviewed vMAJOR.MINOR.PATCH tags reachable from main, publishes the verified OCI index to GHCR, and creates a draft GitHub release. Public repository builds receive GitHub-native provenance attestations; private builds retain build metadata and checksums, which are not signed attestations. After publication, the workflow verifies the registry manifest against the assembled index digest; transient read failures are retried with bounded backoff, while a digest mismatch fails immediately. Package visibility and draft publication require maintainer review. Deploy by index digest, not mutable tags.

Host deployment configuration belongs in [example-infrastructure](https://github.com/ugns/example-infrastructure).

See [CONTRIBUTING.md](CONTRIBUTING.md) for contributions, [SECURITY.md](SECURITY.md)
for vulnerability reporting, and GitHub Issues for non-security problems.
Licensed under [Apache-2.0](LICENSE).
