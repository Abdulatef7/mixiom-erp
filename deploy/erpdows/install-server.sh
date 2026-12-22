#!/usr/bin/env bash
# One-time install only; leaves state intact if anything fails. Never run against an existing site.
set -euo pipefail
umask 077
base=/opt/erpdows
revision=e0f0a4dfae69bdc259129d7cf36cf40f0d2d101e
site=erpdows.internal
[[ "$(id -u)" == 0 && "$(hostname -s)" == abad-cloud-01 ]]
[[ "$(docker context show)" == default && -z "${DOCKER_HOST:-}" && -z "${DOCKER_CONTEXT:-}" ]]
[[ "$(docker context inspect default --format '{{.Endpoints.docker.Host}}')" == unix://* ]]
[[ -d "$base/source" && "$(git -C "$base/source" rev-parse HEAD)" == "$revision" ]]
[[ "$(cat "$base/build.status")" == 0 ]]
[[ "$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "erpdows-local:$revision")" == "$revision" ]]
exec 9>"$base/install.lock"; flock -n 9
[[ ! -e "$base/install.started" && ! -e "$base/production.env" && ! -e "$base/admin-bootstrap.secret" ]]
[[ -z "$(ss -Hlnt 'sport = :18081')" ]]
[[ -z "$(docker ps -aq --filter label=com.docker.compose.project=erpdows)" ]]
[[ -z "$(docker volume ls -q --filter label=com.docker.compose.project=erpdows)" ]]
[[ -z "$(docker network ls -q --filter label=com.docker.compose.project=erpdows)" ]]
touch "$base/install.started"
docker image inspect --format '{{.Id}} {{index .Config.Labels "org.opencontainers.image.revision"}}' "erpdows-local:$revision" > "$base/image-evidence.txt"
db_password="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
admin_password="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
printf 'ERPDOWS_IMAGE=erpdows-local:%s\nERPDOWS_DB_PASSWORD=%s\n' "$revision" "$db_password" > "$base/production.env"
printf '%s\n' "$admin_password" > "$base/admin-bootstrap.secret"
dc=(docker compose --env-file "$base/production.env" -f "$base/ops/deploy/erpdows/compose.server.yaml" -p erpdows)
"${dc[@]}" config --quiet
"${dc[@]}" up -d db redis-cache redis-queue configurator
"${dc[@]}" wait configurator
MYSQL_PWD="$db_password" "${dc[@]}" run --rm --no-deps -e MYSQL_PWD --entrypoint mariadb backend --host db --port 3306 --user root --ssl --ssl-verify-server-cert --batch --skip-column-names --execute "SHOW SESSION STATUS LIKE 'Ssl_cipher'" | awk -F '\t' '$1=="Ssl_cipher" && length($2)>0 {print "PASS: verified database TLS (" $2 ")"; found=1} END {exit !found}'
"${dc[@]}" run --rm --no-deps backend bench new-site "$site" --db-root-username root --db-root-password "$db_password" --admin-password "$admin_password" --install-app erpnext
for i in 1 2; do
  "${dc[@]}" run --rm --no-deps backend bench --site "$site" migrate
  "${dc[@]}" run --rm --no-deps backend bench --site "$site" execute erpnext.setup.erpdows_qa.assert_first_install
done
"${dc[@]}" run --rm --no-deps -e BACKEND=backend:8000 backend node /usr/local/lib/check-backend.js --realtime
"${dc[@]}" run --rm --no-deps backend bench --site "$site" enable-scheduler
for service in backend websocket queue-short queue-long scheduler frontend; do
  "${dc[@]}" up -d --no-deps "$service"
done
bash "$base/ops/deploy/erpdows/verify-server.sh"
"${dc[@]}" exec -T backend bench --site "$site" backup --with-files
install -d -m 700 "$base/backups/first-install"
"${dc[@]}" cp "backend:/home/frappe/frappe-bench/sites/$site/private/backups/." "$base/backups/first-install/"
chmod -R go-rwx "$base/backups"
shopt -s nullglob
databases=("$base/backups/first-install/"*database.sql.gz)
(( ${#databases[@]} > 0 ))
for backup in "${databases[@]}"; do test -s "$backup"; gzip -t "$backup"; done
echo "PASS: local database backup archive checked"
date -Is > "$base/install.completed"
echo "PASS: isolated persistent server first installation"
