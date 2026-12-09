#!/usr/bin/env bash
# Assemble only the native, tested artifacts supplied by the release matrix.
set -euo pipefail
incoming="$1"
out="$2"
mkdir -p "$out"
shopt -s nullglob
dirs=("$incoming"/image-*)
(( ${#dirs[@]} > 0 ))
manifest="localhost/example-app:assembly-$$"
podman manifest create "$manifest"
trap 'podman manifest rm "$manifest" >/dev/null 2>&1 || true' EXIT
for dir in "${dirs[@]}"; do
    arch="${dir##*/image-}"
    [[ "$arch" == amd64 || "$arch" == arm64 ]]
    (cd "$dir" && sha256sum --strict -c SHA256SUMS)
    archive="oci-archive:$dir/image-$arch.tar"
    skopeo inspect --raw "$archive" | cmp - "$dir/manifest-$arch.json"
    skopeo inspect --config "$archive" | python3 -c '
import json,sys
c=json.load(sys.stdin)
assert (c["os"],c["architecture"]) == ("linux",sys.argv[1]), c
' "$arch"
    podman manifest add "$manifest" "$archive"
    cp "$dir/sbom-$arch.spdx.json" "$dir/scan-$arch.json" "$dir/build-$arch.txt" "$dir/manifest-$arch.json" "$out/"
done
podman manifest push --all --format oci "$manifest" "oci:$out/oci:release"
skopeo inspect --raw "oci:$out/oci:release" > "$out/index.json"
python3 - "$out" <<'PY'
import hashlib
import json
import sys
from pathlib import Path

out = Path(sys.argv[1])
index = json.loads((out / "index.json").read_text())
assert index["mediaType"] == "application/vnd.oci.image.index.v1+json"
expected = {
    ("linux", p.stem.removeprefix("manifest-")):
    "sha256:" + hashlib.sha256(p.read_bytes()).hexdigest()
    for p in out.glob("manifest-*.json")
}
actual = {
    (m["platform"]["os"], m["platform"]["architecture"]): m["digest"]
    for m in index["manifests"]
}
assert len(index["manifests"]) == len(expected)
assert actual == expected, (actual, expected)
PY
printf 'sha256:%s\n' "$(sha256sum "$out/index.json" | cut -d ' ' -f1)" > "$out/index-digest.txt"
(cd "$out" && find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS)
chmod -R a+rX "$out"
