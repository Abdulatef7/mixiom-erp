#!/usr/bin/env bash
# Runs ONLY on a local Docker daemon with a uniquely named disposable project.
set -euo pipefail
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
trap '"${dc[@]}" down --volumes --remove-orphans >/dev/null 2>&1 || true' EXIT
"${dc[@]}" config --quiet
"${dc[@]}" up -d db redis-cache redis-queue
"${dc[@]}" up -d configurator
"${dc[@]}" wait configurator
# Prove the same MariaDB client used by Bench can negotiate verified TLS.
MYSQL_PWD="$QA_DB_PASSWORD" "${dc[@]}" run --rm --no-deps -e MYSQL_PWD --entrypoint mariadb backend \
  --host db --port 3306 --user root --ssl --ssl-verify-server-cert --batch --skip-column-names \
  --execute "SHOW SESSION STATUS LIKE 'Ssl_cipher'" | awk -F '\t' '$1=="Ssl_cipher" && length($2)>0 {print "PASS: verified database TLS (" $2 ")"; found=1} END {exit !found}'
"${dc[@]}" run --rm backend bench new-site erpdows.test --db-root-username root \
  --db-root-password "$QA_DB_PASSWORD" --admin-password "$admin_password" --install-app erpnext
for i in 1 2; do
  "${dc[@]}" run --rm backend bench --site erpdows.test migrate
  "${dc[@]}" run --rm backend bench --site erpdows.test execute erpnext.setup.erpdows_qa.assert_first_install
done
"${dc[@]}" up -d backend websocket queue-short queue-long scheduler frontend
curl --fail --silent --show-error --retry 30 --retry-delay 3 --retry-all-errors \
  http://127.0.0.1:18080/api/method/ping | python3 -c 'import json,sys; assert json.load(sys.stdin)["message"]=="pong"; print("PASS: Frappe health")'
curl --fail --silent --show-error http://127.0.0.1:18080/login | python3 -c 'import sys; assert "erpdows" in sys.stdin.read().lower()'
curl --fail --silent --show-error http://127.0.0.1:18080/assets/erpnext/images/erpdows-mark.svg | python3 -c 'import sys; assert "ERPDOWS" in sys.stdin.read()'
echo "PASS: local Docker build image; fresh DB installation; two migrations; real brand/language assertions; HTTP health/login/asset"
