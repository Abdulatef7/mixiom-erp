#!/usr/bin/env python3
"""Read-only inventory for the existing ERPDOWS project. Never installs or migrates."""
import http.client
import json
import os
import re
import socket
import subprocess
import sys

PROJECT = "erpdows"
HOST = "abad-cloud-01"
APP = ("backend", "websocket", "queue-short", "queue-long", "scheduler", "frontend")
SERVICES = APP + ("db", "redis-cache", "redis-queue")
SITES = "/home/frappe/frappe-bench/sites"
EXPECTED_PORT = {"8080/tcp": [{"HostIp": "127.0.0.1", "HostPort": "18081"}]}
FIELDS = (
    '.Config.Labels', '.State.Running', '.State.Restarting',
    '.Image', '.Mounts', '.NetworkSettings.Ports', '.HostConfig.NetworkMode',
    '.State.Health.Status',
)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def docker(*args):
    return subprocess.run(["docker", *args], capture_output=True, text=True,
                          timeout=30, check=True).stdout.strip()


def collect():
    require(socket.gethostname().lower().split(".")[0] == HOST, "Unexpected host")
    require(not any(os.getenv(k) for k in ("DOCKER_HOST", "DOCKER_CONTEXT")),
            "Remote context rejected")
    require(docker("context", "show") == "default", "Non-default context")
    require(docker("context", "inspect", "default", "--format", "{{.Endpoints.docker.Host}}")
            == "unix:///var/run/docker.sock", "Unexpected Docker socket")
    rows = {}
    for service in SERVICES:
        ids = docker("ps", "-q", "--no-trunc", "--filter", "label=com.docker.compose.project=" + PROJECT,
                     "--filter", "label=com.docker.compose.service=" + service).splitlines()
        require(len(ids) == 1, "Missing or duplicate " + service)
        fmt = "[" + ",".join("{{json " + field + "}}" for field in FIELDS[:-1])
        fmt += ',{{if .State.Health}}{{json .State.Health.Status}}{{else}}null{{end}}]'
        labels, running, restarting, image, mounts, ports, network, health = json.loads(
            docker("inspect", "--type", "container", "--format", fmt, ids[0]))
        require(labels.get("com.docker.compose.project") == PROJECT and
                labels.get("com.docker.compose.service") == service, "Project mismatch")
        rows[service] = dict(running=running, restarting=restarting, image=image, mounts=mounts,
                             ports=ports, network=network, health=health)
    return rows


def check(rows):
    require(set(rows) == set(SERVICES), "Incomplete inventory")
    for service in SERVICES:
        row = rows[service]
        require(row["running"] and not row["restarting"], service + " is not stable")
        require(row["network"] == PROJECT + "_default", "Unexpected network for " + service)
        require(row["health"] in (None, "healthy"), "Unhealthy " + service)
        if service in ("db", "backend", "frontend"):
            require(row["health"] == "healthy", "Missing health check for " + service)
        require(re.fullmatch(r"sha256:[a-f0-9]{64}", row["image"]), "Invalid image ID")
        published = {p: mappings for p, mappings in row["ports"].items() if mappings}
        require(published == (EXPECTED_PORT if service == "frontend" else {}),
                "Unexpected host binding for " + service)
        if service in APP:
            require(row["image"] == rows["backend"]["image"], "Mixed app images")
            target, volume = SITES, "sites"
        elif service == "db":
            target, volume = "/var/lib/mysql", "db-data"
        elif service == "redis-queue":
            target, volume = "/data", "redis-queue-data"
        else:
            continue
        matches = [m for m in row["mounts"] if m["Destination"] == target]
        require(len(matches) == 1 and matches[0]["Type"] == "volume"
                and matches[0].get("Name") == PROJECT + "_" + volume
                and matches[0].get("Driver") == "local" and matches[0]["RW"],
                "Unexpected persisted mount for " + service)
    require(rows["redis-cache"]["image"] == rows["redis-queue"]["image"], "Mixed Redis images")


def probe():
    for path in ("/api/method/ping", "/login"):
        conn = http.client.HTTPConnection("127.0.0.1", 18081, timeout=10)
        try:
            conn.request("GET", path, headers={"Host": "erpdows.internal"})
            response = conn.getresponse()
            require(response.status == 200, "Internal HTTP check failed")
            body = response.read(1048576)
            if path == "/login":
                require(b"erpdows" in body.lower(), "Wrong login page")
            else:
                require(json.loads(body)["message"] == "pong", "Incorrect ping response")
        finally:
            conn.close()


def main():
    rows = collect()
    check(rows)
    for name in ("sites", "db-data", "redis-queue-data"):
        fmt = '{{if .Options}}configured{{else}}plain{{end}}'
        require(docker("volume", "inspect", "--format", fmt, PROJECT + "_" + name) == "plain",
                "Verify volume options for " + name)
    for service in ("backend", "db", "redis-queue"):
        print(service, rows[service]["image"])
    revision = docker("image", "inspect", "--format",
                      '{{index .Config.Labels "org.opencontainers.image.revision"}}',
                      rows["backend"]["image"])
    require(re.fullmatch(r"[0-9a-f]{40}", revision), "Unidentified application revision")
    print("Application source", revision)
    probe()
    print("Inventory and loopback checks passed. No migration or release approval.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.SubprocessError, KeyError, TypeError, ValueError,
            http.client.HTTPException) as exc:
        print("BLOCK:", str(exc) if type(exc) is ValueError else type(exc).__name__, file=sys.stderr)
        sys.exit(1)
