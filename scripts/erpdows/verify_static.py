#!/usr/bin/env python3
"""Offline checks of the ERPDOWS change set, not a full ERPNext build."""
import ast
import json
import subprocess
import tomllib
from pathlib import Path
from xml.etree import ElementTree

root = Path(__file__).resolve().parents[2]
paths = ["erpnext/setup/erpdows_branding.py", "erpnext/setup/test_erpdows_branding.py",
         "erpnext/setup/install.py", "erpnext/hooks.py", "erpnext/setup/erpdows_qa.py",
         "scripts/erpdows/run_isolated.py", "scripts/erpdows/verify_static.py"]
for path in paths:
    ast.parse((root / path).read_text(), filename=path)
for path in ["erpnext/desktop_icon/erpnext.json", "erpnext/desktop_icon/erpnext_settings.json", "package.json",
             "deploy/erpdows/build-lock.json"]:
    json.loads((root / path).read_text())
for path in ["erpdows-mark.svg", "erpdows-wordmark.svg", "erpnext-logo.svg", "erpnext-favicon.svg"]:
    ElementTree.parse(root / "erpnext/public/images" / path)
with (root / "pyproject.toml").open("rb") as f:
    config = tomllib.load(f)
assert config["project"]["requires-python"] == ">=3.14"
assert config["tool"]["bench"]["frappe-dependencies"]["frappe"] == ">=17.0.0-dev,<18.0.0"
for relative in ["erpnext/public/js/erpdows-language.js", "erpnext/public/js/erpnext.bundle.js"]:
    subprocess.run(["node", "--input-type=module", "--check"], input=(root / relative).read_bytes(), check=True)
subprocess.run(["bash", "-n", str(root / "deploy/erpdows/build-image.sh")], check=True)
subprocess.run(["bash", "-n", str(root / "deploy/erpdows/qa-runtime.sh")], check=True)
print("PASS: Python AST (7), JSON (4), SVG (4), TOML/runtime versions, JS syntax (2), shell syntax (2)")
