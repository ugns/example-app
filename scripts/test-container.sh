#!/usr/bin/env bash
# Rootful Podman integration test. Uses isolated, disposable resources.
set -euo pipefail
suffix="$$"
image="${TEST_IMAGE:-localhost/example-app:test-$suffix}"
version="${APP_VERSION:-0.0.0-test}"
arch="${TEST_ARCH:-$(podman info --format '{{.Host.Arch}}')}"
name="example-app-test-$suffix"
volume="example-app-test-$suffix"
cleanup() {
    local rc=$?
    if (( rc != 0 )); then
        podman logs "$name" >&2 || true
        podman inspect "$name" --format '{{.OCIRuntime}} {{.AppArmorProfile}}' >&2 || true
        journalctl -k --since "-5 minutes" --no-pager | grep -Ei 'apparmor.*DENIED' >&2 || true
    fi
    podman rm -f "$name" >/dev/null 2>&1 || true
    podman volume rm "$volume" >/dev/null 2>&1 || true
    if [[ -z "${TEST_IMAGE:-}" ]]; then
        podman image rm "$image" >/dev/null 2>&1 || true
    fi
    return "$rc"
}
trap cleanup EXIT

base="$(awk '$1 == "FROM" && $2 ~ /^docker[.]io\// {print $2; exit}' Containerfile)"
podman manifest inspect "$base" | python3 -c '
import json, sys
platforms = {(m.get("platform", {}).get("os"), m.get("platform", {}).get("architecture")) for m in json.load(sys.stdin)["manifests"]}
assert ("linux", sys.argv[1]) in platforms, platforms
' "$arch"
if [[ -z "${TEST_IMAGE:-}" ]]; then
    podman build --format oci --build-arg APP_VERSION="$version" \
        --build-arg VCS_REF="$(git -c safe.directory="$PWD" rev-parse HEAD)" -t "$image" .
fi
podman image inspect "$image" | python3 -c '
import json, sys
image = json.load(sys.stdin)[0]
assert image["Architecture"] == sys.argv[2], image["Architecture"]
c = image["Config"]
assert c["User"] == "10001:10001", c
assert c["Labels"]["org.opencontainers.image.version"] == sys.argv[1]
' "$version" "$arch"
runc --version
podman volume create "$volume"
start() {
    podman --runtime runc run -d --name "$name" --read-only --read-only-tmpfs=false \
        --cap-drop=ALL --security-opt=no-new-privileges \
        --tmpfs /run/example-app:rw,nosuid,nodev,noexec,size=1m,mode=0700,U \
        --health-cmd "python -c \"import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/health', timeout=8).close()\"" \
        --health-interval=30s --health-timeout=10s --health-retries=3 \
        -v "$volume:/var/lib/example-app:U" \
        -p 127.0.0.1::8080 "$image"
    port="$(podman port "$name" 8080/tcp | head -n1)"
    url="http://$port"
    curl -fsS --retry 15 --retry-connrefused --retry-delay 1 --max-time 8 "$url/health"
    podman healthcheck run "$name"
}
request() {
    local method="$1" path="$2" expected="$3"
    curl -fsS --max-time 10 -X "$method" "$url$path" |
        python3 -c 'import json,sys; assert json.load(sys.stdin) == json.loads(sys.argv[1])' "$expected"
}
stop() {
    podman stop --time 35 "$name"
    podman inspect "$name" | python3 -c '
import json, sys
state = json.load(sys.stdin)[0]["State"]
assert state["ExitCode"] == 0 and not state["OOMKilled"], state
'
    podman logs "$name" 2>&1 | grep -F "Shutting down: Master"
    if podman logs "$name" 2>&1 | grep -E "Control server error|Traceback"; then
        return 1
    fi
}
start
podman exec "$name" python -c '
import os
import stat
from pathlib import Path
assert (os.getuid(), os.getgid()) == (10001, 10001)
status = Path("/proc/1/status").read_text().splitlines()
assert "NoNewPrivs:\t1" in status
assert next(s for s in status if s.startswith("CapEff:")).split()[1] == "0000000000000000"
assert os.statvfs("/").f_flag & os.ST_RDONLY
assert not os.access("/opt/example-app/app.py", os.W_OK)
assert os.access("/var/lib/example-app", os.W_OK)
assert os.access("/run/example-app", os.W_OK)
worker_dir = os.stat("/run/example-app")
assert (worker_dir.st_uid, worker_dir.st_gid) == (10001, 10001)
assert stat.S_IMODE(worker_dir.st_mode) == 0o700
assert not Path("/opt/example-app/.venv/bin/uv").exists()
'
request GET / "$(python3 -c 'import json,sys; print(json.dumps({"application":"example-app","version":sys.argv[1]}))' "$version")"
request GET /counter '{"counter":0}'
request POST /counter '{"counter":1}'
request POST /counter '{"counter":2}'
stop
podman start "$name"
port="$(podman port "$name" 8080/tcp | head -n1)"
url="http://$port"
curl -fsS --retry 15 --retry-connrefused --retry-delay 1 --max-time 8 "$url/health"
request GET /counter '{"counter":2}'
stop
podman rm "$name"
start
request GET /counter '{"counter":2}'
request POST /counter '{"counter":3}'
stop
echo "Podman runtime, restart and replacement tests passed"
