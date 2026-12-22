#!/usr/bin/env bash
# Scan only disposable CI images. No application volumes or Docker socket in the scanner.
set -euo pipefail
umask 077
[[ "${ERPDOWS_DISPOSABLE_QA:-}" == 1 && "${GITHUB_ACTIONS:-}" == true && "$(hostname -s)" != abad-cloud-01 ]]
[[ -z "${DOCKER_HOST:-}" && -z "${DOCKER_CONTEXT:-}" && "$(docker context show)" == default ]]
[[ "$(docker context inspect default --format '{{.Endpoints.docker.Host}}')" == unix://* ]]
revision="$(git rev-parse HEAD)"
dir="$(mktemp -d)"
trap 'rm -rf -- "$dir"' EXIT
scanner=docker.io/aquasec/trivy:0.77.0
docker pull "$scanner"
scanner_id="$(docker image inspect --format '{{.Id}}' "$scanner")"
printf 'ERPDOWS_QA_SCANNER %s\n' "$scanner_id"
declare -A images=( [backend]="erpdows-local:$revision" [db]="mariadb:11.8" [redis]="redis:7.2-alpine" )
for service in backend db redis; do
  image_id="$(docker image inspect --format '{{.Id}}' "${images[$service]}")"
  printf 'ERPDOWS_QA_IMAGE %s %s\n' "$service" "$image_id"
  docker image save -o "$dir/$service.tar" "$image_id"
  # Use the QA runner UID so Trivy can read the private archive and write its cache.
  docker run --rm --user "$(id -u):$(id -g)" --env HOME=/tmp \
    --cap-drop ALL --security-opt no-new-privileges \
    -v "$dir:/scan" "$scanner_id" --cache-dir /scan/cache image \
    --input "/scan/$service.tar" --scanners vuln --severity HIGH,CRITICAL \
    --exit-code 0 --format json --output "/scan/$service.json" --timeout 15m
  rm -- "$dir/$service.tar"
done
python3 - "$dir" <<'PY'
from collections import Counter
from pathlib import Path
import json
import sys

root = Path(sys.argv[1])
total = 0
for service in ("backend", "db", "redis"):
    data = json.loads((root / f"{service}.json").read_text())
    results = data.get("Results")
    assert isinstance(results, list) and results, f"No scanner coverage for {service}"
    high = [v for target in results for v in (target.get("Vulnerabilities") or [])
            if v.get("Severity") in {"HIGH", "CRITICAL"}]
    counts = Counter(v["Severity"] for v in high)
    total += len(high)
    print(f"ERPDOWS_QA_SCAN {service}: critical={counts['CRITICAL']} high={counts['HIGH']}")
    for package, version, fixed in sorted({(v.get("PkgName",""), v.get("InstalledVersion",""), v.get("FixedVersion","")) for v in high if v["Severity"]=="CRITICAL"}):
        print(f"ERPDOWS_QA_PATCH {service}: {package} installed={version} fixed={fixed or 'not listed'}")
if total:
    sys.exit("BLOCK: unresolved HIGH/CRITICAL findings require review before exposure")
print("PASS: No HIGH/CRITICAL findings within scanner coverage")
PY
