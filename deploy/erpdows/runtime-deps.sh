#!/usr/bin/env bash
# Executed as frappe in the disposable builder, after production assets are built.
# Never run this on a host checkout or a live bench.
set -euo pipefail
cd /home/frappe/frappe-bench
test "${ERPDOWS_BUILDER_ONLY:-}" = 1
test "$(id -un)" = frappe
test -s sites/assets/assets.json
test -d apps/frappe/node_modules
test -d apps/erpnext/node_modules
runtime="$(mktemp -d)"
cp apps/frappe/yarn.lock "$runtime/"
# Retain the framework's locked runtime packages. Bundlers and CSS compilers
# are only used by bench build, not the realtime service.
node - "$runtime" <<'JS'
const fs = require('fs');
const { dependencies } = require('./apps/frappe/package.json');
for (const name of ['@redis/client', 'socket.io', 'cookie']) {
  if (!dependencies[name]) throw Error('Missing realtime dependency ' + name);
}
for (const name of ['@frappe/esbuild-plugin-postcss2','@vue/component-compiler',
  'esbuild','esbuild-plugin-vue3','autoprefixer','cssnano','launch-editor',
  'postcss','sass','rtlcss','fast-glob','touch']) {
  delete dependencies[name];
}
fs.writeFileSync(process.argv[2] + '/package.json',
  JSON.stringify({name:'erpdows-runtime',private:true,dependencies}));
JS
yarn --cwd "$runtime" install --non-interactive --frozen-lockfile --production --ignore-scripts
# Preserve the manifests, original lockfiles, licenses and compiled assets.
# Only remove installed build dependencies in the temporary build stage.
for project in frappe/flow frappe/studio/frontend frappe/island-toolchain frappe/flow/harness/ui erpnext/banking erpnext/islands; do
  if test -d "apps/$project/node_modules"; then
    rm -rf -- "apps/$project/node_modules"
  fi
done
mv apps/frappe/node_modules "$runtime/build-modules"
mv "$runtime/node_modules" apps/frappe/node_modules
# Fail if cleanup invalidated a published asset or realtime import.
python3 - <<'PY'
from pathlib import Path
for root in (Path("apps/frappe/frappe/public"), Path("apps/erpnext/erpnext/public")):
    for path in root.rglob("*"):
        if path.is_symlink() and not path.exists():
            raise RuntimeError(f"Broken asset link: {path}")
PY
cd apps/frappe
node -e 'for(const p of ["@redis/client","socket.io","cookie"]) require(p)'
echo "ERPDOWS: runtime packages installed from the framework lock"
