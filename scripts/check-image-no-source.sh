#!/usr/bin/env bash
# Fails if a container image carries NebuLens application source. Run on the LOCAL image before it is pushed anywhere:
#   bash scripts/check-image-no-source.sh <image>
# It exports every layer (docker save), so a file that was added in one layer and deleted in the next is still found.
# Checks: no server.py / integrations.py, no C or .pyi files from the compiler, no readable Python source of the application
# (a few distinctive definitions), and that the compiled modules are present.
set -euo pipefail
img="${1:?usage: check-image-no-source.sh <image>}"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
docker save "$img" -o "$tmp/image.tar"
mkdir "$tmp/img" && tar -xf "$tmp/image.tar" -C "$tmp/img"
mkdir "$tmp/files"
find "$tmp/img" -type f \( -name 'layer.tar' -o -name '*.tar' \) ! -name 'image.tar' | while read -r layer; do
  tar -xf "$layer" -C "$tmp/files" 2>/dev/null || true       # deleted-file markers and device nodes can warn; the content is what counts
done
# Blob layouts (OCI) have no .tar suffix: extract anything that is a tar archive too.
find "$tmp/img/blobs" -type f 2>/dev/null | while read -r b; do
  if tar -tf "$b" >/dev/null 2>&1; then tar -xf "$b" -C "$tmp/files" 2>/dev/null || true; fi
done
bad=0
report() { echo "FOUND: $1"; bad=1; }
while read -r f; do report "$f"; done < <(find "$tmp/files" -type f \( -path '*/app/server.py' -o -path '*/app/integrations.py' -o -path '*/app/*.pyi' -o -path '*/app/*.c' -o -path '*/app/*.cpp' -o -path '*/app/*.build/*' \) ! -path '*/site-packages/*' 2>/dev/null | sed "s#$tmp/files##")
# Source text of the application, anywhere outside installed libraries.
if grep -rIl --exclude-dir=site-packages --exclude-dir=lib --exclude-dir=usr -e 'def _health_score(' -e 'def synthetic_down' -e 'async def _audit_refused' "$tmp/files/app" 2>/dev/null | grep -q .; then
  report "readable application source under /app"; fi
n="$(find "$tmp/files/app" -maxdepth 1 -name '*.so' 2>/dev/null | wc -l)"
[ "$n" -ge 2 ] || { echo "FOUND: expected the compiled modules (server, integrations) in /app, saw $n"; bad=1; }
[ "$bad" = 0 ] && echo "ok: no application source in any layer of $img ($n compiled modules in /app)"
exit "$bad"
