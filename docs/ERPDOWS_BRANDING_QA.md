# ERPDOWS branding and bilingual UI — ERPNext develop

## Scope and compatibility

- Product name **ERPDOWS**, upstream app/package `erpnext` unchanged.
- Base ERPNext develop commit `b356dbd59edfa869850a60706cdc08305acd5283` (17.0.0-dev). Requires matching Frappe 17 develop; deployed commit and site identity have not been verified.
- New navy / teal visual identity: #15344B, #126B70, #55C7BD with dark/light theme variants. Keep accounting/status red, yellow and green semantic colors.
- Original ERPDOWS mark/wordmark; update Frappe app launcher, default website settings, favicon, splash, mail branding and primary actions.
- The native Frappe language engine (ERPNext already has `erpnext/locale/ar.po`) supports Arabic and English, with URL/cookie selection for guest login, per-user selection for Desk, and framework RTL/LTR. The quick switch is additive; My Settings remains supported.
- The install and migrate hook changes only recognized default brand settings and the enabled Language choices to ar/en; preserves custom site branding, existing user preferences and all company/transaction data. Existing unsupported user language preferences are not mass edited.
- Existing translation completeness is not guaranteed; untranslated entries may fall back to English. Do not replace DocType names, app name, integration routes or license/copyright notices.
- No server or database change is executed from GitHub alone. Use a clean QA site first. Prior to deployment, verify Frappe version and target, snapshot database/files, build assets and migrate in QA. No production merge/deployment authorized by this commit.
- Reversion: revert the code commit and restore the branding/language settings from the pre-migration snapshot; reversing code alone does not revert DB settings.

## QA acceptance checklist

1. Build succeeds using pinned Frappe / ERPNext versions (`bench build --app erpnext`), migration succeeds twice without duplicate/incorrect settings.
2. Login/logout, signup (if enabled), forgotten password, MFA and OAuth are unchanged in function.
3. Login, Desk launcher, splash and favicon display ERPDOWS; email footer uses new name. Upstream technical attribution remains.
4. Guest language picker offers Arabic and English; switch to both; reload / navigate; language and direction reflect native translations.
5. Sign in with two separate QA users, switch language in Desk sidebar and My Settings; preferences persist after reload/logout/login and are isolated between users. Unsaved form displays confirmation.
6. Check accounting, sales, purchase, inventory, reports, list and form views in both languages at desktop and mobile sizes, plus light and dark themes; verify charts, validation, indicators, totals and permissions.
7. Audit all visible legacy ERPNext/Frappe text including routes not owned by this repo; any remaining upstream legal/system attribution is intentional. Record missing Arabic translations for targeted localization.
8. Verify no unintended CI release, production deployment or paid service was triggered.

## Local validation (2026-12-18)

- Python syntax parsed for all edited Python files; JSON and SVG parsing validated. Isolated unit tests cover old-brand defaults, preservation of custom branding, exactly two enabled language choices, and repeat-execution idempotence.
- Node syntax and language switching target tested for six language variants. The full Frappe/ERPNext runtime, bench build and browser E2E are not available in the current environment; QA checklist remains required.
- Same `develop` branch requested by product owner. Commit uses `[skip ci]` to avoid the upstream asset-release workflow until a QA build is explicitly approved.

- DOM-stub checks passed: one shortcut per sidebar, dirty-form confirmation, current-user-only language save, recoverable API error, reattachment after sidebar rebuild, Guest exclusion and reload on success. White-on-primary contrast 6.24:1; white-on-hover 8.53:1; white-on-navy 12.93:1.
- Chromium fixture could not start: executable absent in runner. No browser or integration test is claimed.

## First-install hardening and build preparation (2026-12-22)

See [first-install runbook](../deploy/erpdows/README.md). The branding migration now
validates language records before any writes. The Desk shortcut guards against
duplicate asynchronous saves across app context rebuilds and stale users after
confirmation. Reproducible isolated Python and JavaScript tests are maintained
in the repository. A dedicated QA-only workflow builds a local image and uses
a disposable DB/site for real migration and smoke checks; its run status must
be verified independently. No server deployment or permission change is authorized.
