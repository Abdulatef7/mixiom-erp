# ERPDOWS first-install evidence — 2026-12-22

Scope: repository candidate based on ef299cd975dce883014cb0bd3b9d77bbf0c9c0ee.
No server, production, permission or secret changes.

| Check | Result | Evidence boundary |
|---|---|---|
| Static checks | PASS | Seven Python AST, four JSON, four SVG, TOML compatibility, two JS syntax and two shell syntax checks |
| Branding unit tests | 4/4 PASS | Python 3.12.16, Frappe API mocked; not a runtime test |
| Language shortcut | 7/7 PASS | Node 24.24.0; DOM stub, not a browser |
| QA composition | PASS (static only) | YAML parsed; 10 services; only loopback frontend port; no DB/Redis published port |
| Workflow scope | PASS (static only) | QA branch/manual, contents read, no release/upload to registry/remote deployment |
| Source checkout | PASS (fixture only) | Local exact SHA shallow fetch and branch checkout verified |
| Full Docker/Bench build | NOT RUN | No Docker or Frappe/Python 3.14 on the local runner; CI evidence required |
| Browser E2E | NOT RUN | Chromium executable unavailable locally |
| Live QA installation, migration, business flow testing, security scanning, performance and restore | NOT VERIFIED | Requires real isolated runtime and exact revision evidence |

Frappe candidate source checked: 3056127bb0b4a9a75b9861ea6a7e43fb6d13f406.
It declares 17.0.0-dev and Python >=3.14,<3.15, and contains all referenced
branding and language field definitions. Compatibility remains unproven at runtime.

The candidate is not a production-ready release. Do not count a missing, skipped,
queued or failed Actions run as a pass; attach actual run evidence separately.
