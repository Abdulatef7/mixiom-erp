"""Offline synthetic tests. No Docker socket or HTTP connection required."""
import unittest
from unittest.mock import patch
import preflight as p


def inventory():
    rows = {}
    for name in p.SERVICES:
        row = dict(running=True, restarting=False, image="sha256:" + "a" * 64,
                   network="erpdows_default", health="healthy", mounts=[], ports={"8000/tcp": None})
        if name == "frontend":
            row["ports"] = {"8080/tcp": [{"HostIp": "127.0.0.1", "HostPort": "18081"}]}
        if name in p.APP:
            target, volume = p.SITES, "sites"
        elif name == "db":
            target, volume = "/var/lib/mysql", "db-data"
        elif name == "redis-queue":
            target, volume = "/data", "redis-queue-data"
        else:
            rows[name] = row
            continue
        row["mounts"].append(dict(Destination=target, Type="volume", Name="erpdows_" + volume,
                                  Driver="local", RW=True))
        rows[name] = row
    return rows


class TestInventory(unittest.TestCase):
    def test_baseline(self):
        p.check(inventory())

    def test_reject_drift(self):
        for service, key, value in [
            ("scheduler", "running", False), ("queue-long", "restarting", True),
            ("backend", "network", "host"), ("db", "health", None),
            ("frontend", "health", "unhealthy"), ("db", "mounts", []),
            ("redis-queue", "mounts", []), ("websocket", "image", "sha256:" + "b" * 64),
            ("db", "ports", {"3306/tcp": [{"HostIp": "127.0.0.1", "HostPort": "3306"}]}),
            ("frontend", "ports", {"8080/tcp": [{"HostIp": "0.0.0.0", "HostPort": "18081"}]}),
        ]:
            with self.subTest(service=service, key=key):
                rows = inventory()
                rows[service][key] = value
                with self.assertRaises(ValueError):
                    p.check(rows)

    def test_wrong_volume(self):
        rows = inventory()
        rows["db"]["mounts"][0]["Name"] = "different_db-data"
        with self.assertRaises(ValueError):
            p.check(rows)

    def test_wrong_host(self):
        with patch.object(p.socket, "gethostname", return_value="qa"), patch.object(p, "docker") as docker:
            with self.assertRaises(ValueError):
                p.collect()
            docker.assert_not_called()

    def test_no_remote(self):
        with patch.object(p.socket, "gethostname", return_value=p.HOST), patch.dict(
                p.os.environ, DOCKER_HOST="tcp://invalid"), patch.object(p, "docker") as docker:
            with self.assertRaises(ValueError):
                p.collect()
            docker.assert_not_called()


if __name__ == "__main__":
    unittest.main()
