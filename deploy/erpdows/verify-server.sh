#!/usr/bin/env bash
set -euo pipefail
umask 077
base=/opt/erpdows
site=erpdows.internal
dc=(docker compose --env-file "$base/production.env" -f "$base/ops/deploy/erpdows/compose.server.yaml" -p erpdows)
admin_password="$(cat "$base/admin-bootstrap.secret")"
cookie_jar="$(mktemp)"
trap 'rm -f -- "$cookie_jar"' EXIT
url=http://127.0.0.1:18081
h=(-H "Host: $site")
curl --fail --silent --show-error --retry 30 --retry-delay 3 --retry-all-errors "${h[@]}" "$url/api/method/ping" | python3 -c 'import json,sys; assert json.load(sys.stdin)["message"]=="pong"; print("PASS: HTTP health")'
curl --fail --silent --show-error "${h[@]}" "$url/login" | python3 -c 'import sys; assert "erpdows" in sys.stdin.read().lower(); print("PASS: branded login")'
curl --fail --silent --show-error "${h[@]}" "$url/assets/erpnext/images/erpdows-mark.svg" | python3 -c 'import sys; assert "ERPDOWS" in sys.stdin.read(); print("PASS: branding asset")'
curl --fail --silent --show-error -c "$cookie_jar" "${h[@]}" --data-urlencode 'usr=Administrator' --data-urlencode "pwd=$admin_password" "$url/api/method/login" >/dev/null
curl --fail --silent --show-error -b "$cookie_jar" "${h[@]}" "$url/api/method/frappe.auth.get_logged_user" | python3 -c 'import json,sys; assert json.load(sys.stdin)["message"]=="Administrator"; print("PASS: administrator authentication and session")'
curl --fail --silent --show-error "${h[@]}" -H "Origin: http://$site" "$url/socket.io/?EIO=4&transport=polling" | python3 -c 'import json,sys; s=sys.stdin.read(); assert s.startswith("0") and json.loads(s[1:])["sid"]; print("PASS: Socket.IO transport")'
code="$(curl --silent --show-error -o /dev/null -w '%{http_code}' "${h[@]}" "$url/api/resource/User")"
[[ "$code" == 401 || "$code" == 403 ]]
echo "PASS: unauthenticated User resource rejected"
"${dc[@]}" exec -T backend bench --site "$site" execute erpnext.setup.erpdows_qa.assert_first_install
"${dc[@]}" exec -T backend bench --site "$site" scheduler status --format json | python3 -c 'import json,sys; assert json.load(sys.stdin)["status"]=="enabled"; print("PASS: scheduler enabled")'
"${dc[@]}" exec -T backend bench --site "$site" doctor
running="$("${dc[@]}" ps --status running --services)"
for s in db redis-cache redis-queue backend websocket queue-short queue-long scheduler frontend; do grep -Fxq "$s" <<< "$running" || exit 1; done
"${dc[@]}" ps
echo "PASS: all persistent stack services running"
