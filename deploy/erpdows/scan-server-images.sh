#!/usr/bin/env bash
# Read-only image assessment: export exact running images, never mount Docker socket or site/DB data.
set -euo pipefail
umask 077
base=/opt/erpdows
[[ "$(id -u)" == 0 && "$(hostname -s)" == abad-cloud-01 ]]
[[ "$(cat "$base/install.status")" == 0 && -s "$base/install.completed" ]]
[[ "$(docker context show)" == default && -z "${DOCKER_HOST:-}" && -z "${DOCKER_CONTEXT:-}" ]]
dir="$base/security"
[[ ! -e "$dir" ]]
install -d -m 700 "$dir"
dc=(docker compose --env-file "$base/production.env" -f "$base/ops/deploy/erpdows/compose.server.yaml" -p erpdows)
scanner=docker.io/aquasec/trivy:0.77.0
docker pull "$scanner"
scanner_id="$(docker image inspect --format '{{.Id}}' "$scanner")"
docker image inspect --format '{{.Id}} {{json .RepoDigests}}' "$scanner" > "$dir/scanner-evidence.txt"
for service in backend db redis-queue; do
  cid="$("${dc[@]}" ps -q "$service")"
  test -n "$cid"
  image="$(docker inspect --format '{{.Image}}' "$cid")"
  printf '%s %s\n' "$service" "$image" >> "$dir/images-evidence.txt"
  nice -n 15 ionice -c 2 -n 7 docker image save -o "$dir/$service.tar" "$image"
  docker run --rm --cap-drop ALL --security-opt no-new-privileges --cpus 1.5 --memory 3g \
    -v "$dir:/scan" "$scanner_id" --cache-dir /scan/cache image --input "/scan/$service.tar" \
    --scanners vuln --severity HIGH,CRITICAL --format json --output "/scan/$service.json" --timeout 15m --exit-code 0
  test -s "$dir/$service.json"
  rm -- "$dir/$service.tar"
done
python3 - "$dir" <<'PY'
import collections,json,pathlib,sys
p=pathlib.Path(sys.argv[1])
report={}
for service in ("backend","db","redis-queue"):
    data=json.loads((p/f"{service}.json").read_text())
    assert isinstance(data.get("Results"), list) and data["Results"], f"No scanner results for {service}"
    counts=collections.Counter(v.get("Severity") for target in data["Results"] for v in (target.get("Vulnerabilities") or []))
    report[service]={level:counts.get(level,0) for level in ("CRITICAL","HIGH")}
    print(service,report[service])
(p/"summary.json").write_text(json.dumps(report, indent=2)+"\n")
if any(any(counts.values()) for counts in report.values()):
    print("BLOCK: unresolved HIGH/CRITICAL image findings; public cutover not approved")
    sys.exit(2)
print("PASS: scanner found no HIGH/CRITICAL vulnerabilities within its coverage")
PY
