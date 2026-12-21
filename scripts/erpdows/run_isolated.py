#!/usr/bin/env python3
"""Run ERPDOWS Python unit tests without a database or installed Frappe.

This deliberately uses a stub just for imports: the tests mock the API.
It is NOT a Frappe integration test.
"""
import sys
import types
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
for name, path in (("erpnext", ROOT / "erpnext"), ("erpnext.setup", ROOT / "erpnext/setup")):
    module = types.ModuleType(name)
    module.__path__ = [str(path)]
    sys.modules[name] = module
sys.modules["erpnext"].setup = sys.modules["erpnext.setup"]
sys.modules["frappe"] = types.ModuleType("frappe")
suite = unittest.defaultTestLoader.loadTestsFromName("erpnext.setup.test_erpdows_branding")
result = unittest.TextTestRunner(verbosity=2).run(suite)
sys.exit(0 if result.wasSuccessful() and result.testsRun else 1)
