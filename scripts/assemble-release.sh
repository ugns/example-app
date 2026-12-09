#!/usr/bin/env bash
# Assemble only the native, tested artifacts supplied by the release matrix.
set -euo pipefail
incoming="$1"
out="$2"
mkdir -p "$out"
# download-artifact extracts one matching artifact directly into the target
# directory, even with merge-multiple disabled. Normalize that layout.
arch_list="$(python3 -c '
import json, os
matrix = json.loads(os.environ["RELEASE_MATRIX"])["include"]
arches = [entry["arch"] for entry in matrix]
assert arches and len(arches) == len(set(arches)), arches
assert all(arch in {"amd64", "arm64"} for arch in arches), arches
print("\n".join(arches))
')"
mapfile -t arches <<< "$arch_list"
if [[ -f "$incoming/SHA256SUMS" ]]; then
    if (( ${#arches[@]} != 1 )); then
        echo "Unexpected flat artifact layout for multiple architectures" >&2
        exit 1
    fi
    dir="$incoming/image-${arches[0]}"
    mkdir "$dir"
    find "$incoming" -maxdepth 1 -type f -exec mv -t "$dir" -- {} +
fi
shopt -s nullglob
dirs=("$incoming"/image-*/)
if (( ${#dirs[@]} != ${#arches[@]} )); then
    echo "Artifact directory count does not match release matrix" >&2
    exit 1
fi
for arch in "${arches[@]}"; do
    if [[ ! -d "$incoming/image-$arch" ]]; then
        echo "Missing artifact for $arch" >&2
        exit 1
    fi
done
manifest="localhost/example-app:assembly-$$"
podman manifest create "$manifest"
trap 'podman manifest rm "$manifest" >/dev/null 2>&1 || true' EXIT
for arch in "${arches[@]}"; do
    dir="$incoming/image-$arch"
    echo "Verifying and assembling $arch"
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
