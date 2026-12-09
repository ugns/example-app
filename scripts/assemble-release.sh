#!/usr/bin/env bash
# Assemble exactly the tested image archives; no rebuilding or registry writes.
set -euo pipefail
incoming="$1"
out="$2"
mkdir -p "$out"
podman manifest create localhost/example-app:assembly
trap 'podman manifest rm localhost/example-app:assembly >/dev/null 2>&1 || true' EXIT
for arch in amd64 arm64; do
    dir="$incoming/image-$arch"
    (cd "$dir" && sha256sum --strict -c SHA256SUMS)
    podman manifest add localhost/example-app:assembly "oci-archive:$dir/image-$arch.tar"
    cp "$dir/sbom-$arch.spdx.json" "$dir/scan-$arch.json" "$dir/build-$arch.txt" "$out/"
done
podman manifest push --all --format oci localhost/example-app:assembly "oci:$out/oci:release"
skopeo inspect --raw "oci:$out/oci:release" > "$out/index.json"
python3 -c '
import json,sys
m=json.load(open(sys.argv[1]))
assert m["mediaType"] == "application/vnd.oci.image.index.v1+json"
assert sorted((x["platform"]["os"], x["platform"]["architecture"]) for x in m["manifests"]) == [("linux","amd64"),("linux","arm64")]
' "$out/index.json"
printf 'sha256:%s\n' "$(sha256sum "$out/index.json" | cut -d ' ' -f1)" > "$out/index-digest.txt"
rm "$out/index.json"
(cd "$out" && find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS)
chmod -R a+rX "$out"
