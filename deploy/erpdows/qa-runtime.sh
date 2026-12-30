#!/usr/bin/env bash
# Runs ONLY on a local Docker daemon with a uniquely named disposable project.
set -euo pipefail
[[ "${ERPDOWS_DISPOSABLE_QA:-}" == 1 && "$(hostname -s)" != abad-cloud-01 ]] || { echo 'Use an explicitly designated disposable QA runner only.' >&2; exit 1; }
root="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
[[ -z "${DOCKER_HOST:-}" && -z "${DOCKER_CONTEXT:-}" ]] || { echo "Remote or overridden Docker context rejected" >&2; exit 1; }
[[ "$(docker context show)" == default ]] || { echo "Only the local default Docker context is allowed" >&2; exit 1; }
endpoint="$(docker context inspect default --format '{{.Endpoints.docker.Host}}')"
[[ "$endpoint" == unix://* ]] || { echo "Only a local Unix socket is allowed" >&2; exit 1; }
revision="$(git -C "$root" rev-parse HEAD)"
export ERPDOWS_IMAGE="erpdows-local:$revision"
export QA_DB_PASSWORD="$(python3 -c 'import secrets; print(secrets.token_hex(24))')"
admin_password="$(python3 -c 'import secrets; print(secrets.token_hex(24))')"
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  printf '::add-mask::%s\n::add-mask::%s\n' "$QA_DB_PASSWORD" "$admin_password"
fi
project="erpdowsqa-$(python3 -c 'import secrets; print(secrets.token_hex(6))')"
dc=(docker compose -f "$root/deploy/erpdows/compose.qa.yaml" -p "$project")
# Always tear down ONLY this project's disposable volumes; never touch an existing site.
cookie_jar="$(mktemp)"
cleanup() {
  local status=$?
  if (( status != 0 )); then
    echo "QA failure: service states and recent application logs (disposable project)"
    "${dc[@]}" ps -a || true
    "${dc[@]}" logs --no-color --tail=80 backend websocket frontend queue-short queue-long scheduler || true
  fi
  rm -f -- "$cookie_jar"
  "${dc[@]}" down --volumes --remove-orphans >/dev/null 2>&1 || true
  return "$status"
}
trap cleanup EXIT
"${dc[@]}" config --quiet
"${dc[@]}" up -d db redis-cache redis-queue
"${dc[@]}" up -d configurator
"${dc[@]}" wait configurator
# Prove the same MariaDB client used by Bench can negotiate verified TLS.
MYSQL_PWD="$QA_DB_PASSWORD" "${dc[@]}" run --rm --no-deps -e MYSQL_PWD --entrypoint mariadb backend \
  --host db --port 3306 --user root --ssl --ssl-verify-server-cert --batch --skip-column-names \
  --execute "SHOW SESSION STATUS LIKE 'Ssl_cipher'" | awk -F '\t' '$1=="Ssl_cipher" && length($2)>0 {print "PASS: verified database TLS (" $2 ")"; found=1} END {exit !found}'
# Bench normally limits the site DB user to the ephemeral install container IP.
# Workers have separate addresses. Scope the synthetic site to this project's
# private bridge only. Never grant a wildcard or modify an existing DB user.
network="${project}_default"
scope="$(docker network inspect --format '{{json .}}' "$network" | python3 -c '
import ipaddress, json, sys
network = json.load(sys.stdin)
if network["Driver"] != "bridge" or network["Labels"].get("com.docker.compose.project") != sys.argv[1]:
    raise SystemExit("Unexpected QA network")
subnet, = [ipaddress.ip_network(c["Subnet"]) for c in network["IPAM"]["Config"] if ":" not in c["Subnet"]]
if not subnet.is_private or subnet.prefixlen < 16 or subnet.is_loopback:
    raise SystemExit("Expected a dedicated, private QA subnet")
print(subnet.with_netmask)
' "$project")"
"${dc[@]}" run --rm backend bench new-site erpdows.test --db-root-username root \
  --mariadb-user-host-login-scope "$scope" \
  --db-root-password "$QA_DB_PASSWORD" --admin-password "$admin_password" --install-app erpnext
for i in 1 2; do
  "${dc[@]}" run --rm backend bench --site erpdows.test migrate
  "${dc[@]}" run --rm backend bench --site erpdows.test execute erpnext.setup.erpdows_qa.assert_first_install
done

# Round-trip one synthetic record into a distinct, disposable site. Do not
# restore onto the source even on the runner. Include public and private synthetic files.
backup_file="/home/frappe/frappe-bench/sites/erpdows.test/private/backups/erpdowsqa-restore.sql.gz"
"${dc[@]}" run --rm backend bench --site erpdows.test execute erpnext.setup.erpdows_qa.write_disposable_restore_marker
public_archive="${backup_file%.sql.gz}-public.tar"
private_archive="${backup_file%.sql.gz}-private.tar"
"${dc[@]}" run --rm --entrypoint /bin/sh backend -ec '
  cd /home/frappe/frappe-bench/sites/erpdows.test
  mkdir -p public/files private/files
  printf "%s\n" "erpdows-synthetic-public" > public/files/erpdowsqa-public.txt
  printf "%s\n" "erpdows-synthetic-private" > private/files/erpdowsqa-private.txt
'
"${dc[@]}" run --rm backend bench --site erpdows.test backup --with-files \
  --backup-path-db "$backup_file" --backup-path-files "$public_archive" \
  --backup-path-private-files "$private_archive"
"${dc[@]}" run --rm backend bench new-site erpdows-restore.test --db-root-username root \
  --db-root-password "$QA_DB_PASSWORD" --admin-password "$admin_password" --install-app erpnext
"${dc[@]}" run --rm backend bench --site erpdows-restore.test execute erpnext.setup.erpdows_qa.assert_disposable_restore_marker --args '[0]'
"${dc[@]}" run --rm --entrypoint /bin/sh backend -ec '
  cd /home/frappe/frappe-bench/sites/erpdows-restore.test
  test ! -e public/files/erpdowsqa-public.txt
  test ! -e private/files/erpdowsqa-private.txt
'
"${dc[@]}" run --rm backend bench --site erpdows-restore.test restore "$backup_file" \
  --db-root-username root --db-root-password "$QA_DB_PASSWORD" --non-interactive \
  --with-public-files "$public_archive" --with-private-files "$private_archive"
"${dc[@]}" run --rm backend bench --site erpdows-restore.test migrate
"${dc[@]}" run --rm backend bench --site erpdows-restore.test execute erpnext.setup.erpdows_qa.assert_disposable_restore_marker
"${dc[@]}" run --rm backend bench --site erpdows-restore.test execute erpnext.setup.erpdows_qa.assert_first_install
"${dc[@]}" run --rm --entrypoint /bin/sh backend -ec '
  cd /home/frappe/frappe-bench/sites/erpdows-restore.test
  printf "%s\n" "erpdows-synthetic-public" | cmp - public/files/erpdowsqa-public.txt
  printf "%s\n" "erpdows-synthetic-private" | cmp - private/files/erpdowsqa-private.txt
'
echo "PASS: synthetic database and public/private file restore to a separate disposable site"

# Check the actual version-specific internal realtime resolver before startup.
"${dc[@]}" run --rm --no-deps -e BACKEND=backend:8000 backend node /usr/local/lib/check-backend.js --realtime
echo "PASS: internal realtime backend resolver"
# Each container links shared assets during initialization; start them separately.
for service in backend websocket queue-short queue-long scheduler frontend; do
  "${dc[@]}" up -d --no-deps "$service"
  "${dc[@]}" exec -T "$service" sh -c 'test -L /home/frappe/frappe-bench/sites/assets && test -d /home/frappe/frappe-bench/sites/assets' 
done
curl --fail --silent --show-error --retry 30 --retry-delay 3 --retry-all-errors \
  http://127.0.0.1:18080/api/method/ping | python3 -c 'import json,sys; assert json.load(sys.stdin)["message"]=="pong"; print("PASS: Frappe health")'
curl --fail --silent --show-error http://127.0.0.1:18080/login | python3 -c 'import sys; assert "erpdows" in sys.stdin.read().lower()'
curl --fail --silent --show-error http://127.0.0.1:18080/assets/erpnext/images/erpdows-mark.svg | python3 -c 'import sys; assert "ERPDOWS" in sys.stdin.read()'
# Exercise the actual login API and authenticated session, not just the login HTML.
curl --fail --silent --show-error -c "$cookie_jar" -H 'Host: erpdows.test' \
  --data-urlencode 'usr=Administrator' --data-urlencode "pwd=$admin_password" \
  http://127.0.0.1:18080/api/method/login >/dev/null
curl --fail --silent --show-error -b "$cookie_jar" -H 'Host: erpdows.test' \
  http://127.0.0.1:18080/api/method/frappe.auth.get_logged_user | python3 -c 'import json,sys; assert json.load(sys.stdin)["message"]=="Administrator"; print("PASS: administrator authentication and session")'
curl --fail --silent --show-error -H 'Host: erpdows.test' -H 'Origin: http://erpdows.test' \
  'http://127.0.0.1:18080/socket.io/?EIO=4&transport=polling' | python3 -c 'import json,sys; s=sys.stdin.read(); assert s.startswith("0") and json.loads(s[1:])["sid"]; print("PASS: Socket.IO transport")'
for check in check_roles_and_records check_workers; do
  "${dc[@]}" exec -T backend bench --site erpdows.test execute "erpnext.setup.erpdows_qa.$check"
done
running="$("${dc[@]}" ps --status running --services)"
for service in db redis-cache redis-queue backend websocket queue-short queue-long scheduler frontend; do
  grep -Fxq "$service" <<< "$running" || { echo "Service not running: $service" >&2; exit 1; }
done
echo "PASS: local Docker build image; fresh DB installation; two migrations; real brand/language assertions; HTTP health/login/asset; authenticated session; realtime transport; service states"
