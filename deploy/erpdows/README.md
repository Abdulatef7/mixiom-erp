# ERPDOWS: first-install release preparation (no deployment)

**State:** release candidate only; not approved for production. This directory does not
start any remote service or publish a registry image. Existing upstream release and
asset-publishing workflows are not modified.

## Runtime and source selection

- ERPNext: use the exact committed Git revision being tested, including the ERPDOWS branding.
- Frappe: commit 542921be63348668b2fcd67aa985f08ae66f0d82 (17.0.0-dev, upstream realtime routing fix #40312). The earlier June candidate passed fresh database installation but did not implement the internal realtime resolver required by the pinned Docker tooling.
- Frappe Docker: commit fb59606e4559f37d12cea0e140e149550b2f7d5e.
- Python 3.14, Node 24, MariaDB 11.8 (matches the pinned Frappe Docker MariaDB override), Redis 7.2.
- The Frappe revision is a compatibility candidate, not a certified stable release. Third-party images, packages and OS dependencies still need immutable digests/lock review and vulnerability scanning before distribution.

The pinned upstream Frappe source contains the System Settings, Website Settings,
Navbar Settings and Language fields accessed by the ERPDOWS migration. The
native authenticated User save path continues to enforce framework permissions.
The application identifier remains `erpnext`; no permissions, credentials or
business data are changed by the ERPDOWS-specific code.

## Run QA on an isolated local machine or GitHub-hosted runner

1. Checkout the exact candidate commit. Run the offline static checks, isolated Python tests and JavaScript DOM fixture via the dedicated **ERPDOWS first-install QA (no deployment)** workflow or equivalent commands:
   - `python scripts/erpdows/verify_static.py`
   - `python scripts/erpdows/run_isolated.py`
   - `node --test tests/erpdows/language.test.mjs`
2. On a disposable Docker/Buildx machine with Docker Compose v2, build the image using
   `bash deploy/erpdows/build-image.sh`. It uses the official custom Containerfile
   at the pinned revision; local shallow Git sources are injected so Bench
   checks out the exact candidate and framework source instead of moving
   branches. The resulting image stays local as `erpdows-local:<candidate SHA>`.
   No registry credentials or push are used.
3. Run `bash deploy/erpdows/qa-runtime.sh` on the same local machine. It uses a
   uniquely named Compose project, randomly generated disposable passwords,
   no public binding, verified TLS from the image's MariaDB client, a clean database, fresh site, two migrations, real
   settings assertions, HTTP health/login/asset tests, authenticated session, Socket.IO transport, and service-state checks. Failed QA preserves diagnostic application logs before cleanup. Only this project's
   temporary volumes are removed. Never point it at a real site or remote Docker context.

The QA workflow runs on `qa/erpdows-*` pushes or manual dispatch. It contains no
deployment, release or registry push jobs and uses no application secrets.
Ordinary pushes to upstream `develop` may execute existing asset-release
automation; use explicit `[skip ci]` for saving candidate changes there and
the isolated QA branch for automated validation. A skipped or unavailable
workflow is not a successful test.

## First production cutover gates (not executed)

- The owner must separately approve running on the approved Coolify target, the
  exact candidate and compatible stable baseline (or explicitly accept a
  development baseline), domain, resource budget, database and storage.
- Use the exact tested image revision/digest; never use an upstream
  vanilla ERPNext image or the disposable `pwd.yml` demo. Adapt the official
  multi-service Frappe Docker composition for the existing server:
  frontend, backend, websocket, short/long workers, scheduler, MariaDB,
  isolated Redis cache/queue and persistent sites/database storage.
- Bind only the frontend through the approved reverse proxy with HTTPS;
  no exposed database/Redis ports. Keep access, admin/bootstrap credentials
  and DB passwords in the approved existing secret store; never commit
  secrets or make role changes as part of deployment preparation.
- Verify clean database/site installation, idempotent migration, all
  containers running, health endpoints, assets, scheduler, queues, TLS and
  backup/restore using disposable data. Define retention and off-server recovery.
- Perform full interactive acceptance with two authorized test users:
  login/logout, password recovery, language directions and persistence,
  responsive views, light/dark themes, accounting, purchases, sales,
  inventory, reports, validation, role isolation and missing translations.
- Run dependency/image scanning and security, performance, backup/restore
  and regression checks. Critical/high findings must be remediated.
- Record the exact source SHA, image digest, test logs and signed-off target.
  No production run is authorized by this package.

## Evidence boundaries

Static syntax, mocked tests and DOM fixtures are not a full build or browser
acceptance. The development source and the first-install image cannot be
declared production-ready without the real QA run and the above gates.
