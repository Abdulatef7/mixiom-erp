#!/usr/bin/env bash
# Build a LOCAL image from exact source revisions. Never push, deploy, or touch a server.
set -euo pipefail
[[ "${ERPDOWS_DISPOSABLE_QA:-}" == 1 && "$(hostname -s)" != abad-cloud-01 ]] || { echo 'Use an explicitly designated disposable QA runner only.' >&2; exit 1; }
root="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
[[ -z "$(git -C "$root" status --porcelain --untracked-files=no)" ]] || { echo "Tracked changes must be committed first." >&2; exit 1; }
command -v docker >/dev/null
[[ -z "${DOCKER_HOST:-}" && -z "${DOCKER_CONTEXT:-}" && -z "${BUILDX_BUILDER:-}" ]] || { echo "Remote/overridden Docker context rejected" >&2; exit 1; }
[[ "$(docker context show)" == default ]]
[[ "$(docker context inspect default --format '{{.Endpoints.docker.Host}}')" == unix://* ]]
docker info >/dev/null
docker buildx version >/dev/null
revision="$(git -C "$root" rev-parse HEAD)"
lock="$root/deploy/erpdows/build-lock.json"
readarray -t settings < <(python3 - "$lock" <<'PY'
import json,sys
d=json.load(open(sys.argv[1]))
for k in ("frappe_repository","frappe_revision","frappe_docker_repository","frappe_docker_revision","python_version","node_version"):
    print(d[k])
PY
)
[[ ${#settings[@]} -eq 6 ]]
frappe_url="${settings[0]}"; frappe_sha="${settings[1]}"
docker_url="${settings[2]}"; docker_sha="${settings[3]}"
[[ "$frappe_sha" =~ ^[0-9a-f]{40}$ && "$docker_sha" =~ ^[0-9a-f]{40}$ ]]
tmp="$(mktemp -d)"; trap 'rm -rf -- "$tmp"' EXIT
checkout() {
  local url="$1" sha="$2" dest="$3"
  git init -q "$dest"
  git -C "$dest" remote add origin "$url"
  git -C "$dest" fetch --depth=1 origin "$sha"
  git -C "$dest" checkout -q -B version-16 FETCH_HEAD
  test "$(git -C "$dest" rev-parse HEAD)" = "$sha"
}
checkout "$docker_url" "$docker_sha" "$tmp/docker"
mkdir -p "$tmp/docker/sources"
checkout "$frappe_url" "$frappe_sha" "$tmp/docker/sources/frappe"
checkout "$root" "$revision" "$tmp/docker/sources/erpnext"
# Private host umasks must not make builder source unreadable to user frappe.
chmod -R u+rwX,go+rX "$tmp/docker/sources"
# Bench uses local Git paths named 'frappe' and 'erpnext'; clone exactly the checked-out refs.
# Keep public remote metadata only: no local path, token, or password in origin.
git -C "$tmp/docker/sources/erpnext" remote set-url origin https://github.com/Abdulatef7/mixiom-erp.git
printf '[{"url":"/opt/erpdows-source/erpnext","branch":"version-16"}]\n' > "$tmp/apps.json"
python3 - "$tmp/docker" <<'PY'
from pathlib import Path
import sys
root=Path(sys.argv[1])
upstream=root/"images/custom/Containerfile"
text=upstream.read_text()
marker="RUN --mount=type=secret,id=apps_json"
if text.count(marker)!=1:
    raise SystemExit("Pinned Containerfile layout changed; refusing build")
text=text.replace(marker,"COPY --chown=frappe:0 sources/ /opt/erpdows-source/\n"+marker,1)
# Apply distro updates to runtime and builder without retaining package indexes.
base="FROM base AS builder"
if text.count(base) != 1:
    raise SystemExit("Missing expected builder boundary")
text=text.replace(base, """RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get -y upgrade && rm -rf /var/lib/apt/lists/*

FROM base AS builder""", 1)
runtime="FROM base AS backend"
if text.count(runtime) != 1:
    raise SystemExit("Unexpected runtime stage")
text=text.replace(runtime, """RUN ERPDOWS_BUILDER_ONLY=1 bash /opt/erpdows-source/erpnext/deploy/erpdows/runtime-deps.sh

FROM base AS backend""", 1)
(root/"ERPDOWS.Containerfile").write_text(text)
PY
docker build --pull --builder default --file "$tmp/docker/ERPDOWS.Containerfile" --build-arg "FRAPPE_PATH=/opt/erpdows-source/frappe" \
  --build-arg FRAPPE_BRANCH=version-16 --build-arg "PYTHON_VERSION=${settings[4]}" --build-arg "NODE_VERSION=${settings[5]}" \
  --secret "id=apps_json,src=$tmp/apps.json" \
  --label "org.opencontainers.image.revision=$revision" --label "org.erpdows.frappe.revision=$frappe_sha" \
  --tag "erpdows-local:$revision" "$tmp/docker"
docker image inspect --format='{{.Id}} {{index .Config.Labels "org.opencontainers.image.revision"}}' "erpdows-local:$revision"
