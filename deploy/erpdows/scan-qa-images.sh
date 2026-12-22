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
    # Record coarse image component counts, not advisory IDs or raw paths in public CI.
    components = Counter()
    for target in results:
        kind = target.get("Class")
        target_path = target.get("Target", "")
        for finding in target.get("Vulnerabilities") or []:
            severity = finding.get("Severity")
            if severity not in {"HIGH", "CRITICAL"}:
                continue
            path = "/" + str(finding.get("PkgPath") or target_path).lstrip("/")
            if kind == "os-pkgs":
                component = "base-os"
            elif "/apps/frappe/" in path:
                component = "frappe-app-tree"
            elif "/apps/erpnext/" in path:
                component = "erpnext-app-tree"
            elif "/frappe-bench/env/" in path:
                component = "bench-python-env"
            elif kind == "lang-pkgs" and target.get("Type") == "gobinary":
                # Only fixed, known executable labels can appear in public CI.
                binary = Path(path).name
                component = binary if binary in {"gosu", "redis-server", "mariadbd", "docker", "docker-compose", "node"} else "bundled-go-other"
            elif path.startswith(("/usr/", "/opt/")):
                component = "system-runtime"
            else:
                component = "unclassified"
            components[component, severity] += 1
    assert sum(components.values()) == len(high), f"Unclassified scanner entries for {service}"
    for (component, severity), count in sorted(components.items()):
        print(f"ERPDOWS_QA_COMPONENT {service} {component} {severity}={count}")
    print(f"ERPDOWS_QA_SCAN {service}: critical={counts['CRITICAL']} high={counts['HIGH']}")
    for package, version, fixed in sorted({(v.get("PkgName",""), v.get("InstalledVersion",""), v.get("FixedVersion","")) for v in high if v["Severity"]=="CRITICAL"}):
        print(f"ERPDOWS_QA_PATCH {service}: {package} installed={version} fixed={fixed or 'not listed'}")
if total:
    sys.exit("BLOCK: unresolved HIGH/CRITICAL findings require review before exposure")
print("PASS: No HIGH/CRITICAL findings within scanner coverage")
PY
