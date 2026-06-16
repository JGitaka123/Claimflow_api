#!/usr/bin/env bash
#
# check-sdk-publish.sh — prove both SDKs build into well-formed, PUBLISHABLE
# artifacts WITHOUT publishing anything. De-risks the publish STOP GATE: any
# packaging error (missing files, source/test leakage, bad metadata, private
# flag) fails here in CI instead of at `npm publish` / `twine upload` time.
#
# NOTE: this NEVER publishes. `npm pack --dry-run` and `twine check` are local,
# offline, read-only validations. Actual publication remains Jesse's manual step.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

fail() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
ok()   { printf '  ✓ %s\n' "$*"; }

# ---- Node SDK (@claimflow/sdk-node) ----------------------------------------
echo "==> Node SDK: build + pack dry-run"
pnpm --filter @claimflow/sdk-node build >/dev/null

NODE_PKG="packages/sdk-node"
# package.json must not be private (private packages can't be published).
if node -e "process.exit(require('./$NODE_PKG/package.json').private ? 1 : 0)"; then
  ok "package is not marked private"
else
  fail "$NODE_PKG/package.json has \"private\": true — it cannot be published."
fi

# Inspect the exact tarball npm would publish.
PACK_JSON="$(cd "$NODE_PKG" && npm pack --dry-run --json 2>/dev/null)"
node -e '
  const data = JSON.parse(process.argv[1]);
  const files = data[0].files.map((f) => f.path);
  const need = ["README.md", "dist/index.js", "dist/index.d.ts", "dist/client.js"];
  for (const f of need) {
    if (!files.includes(f)) { console.error("missing from tarball: " + f); process.exit(1); }
  }
  // No hand-source or tests should ship — only compiled dist + README + manifest.
  const leaked = files.filter((f) => f.startsWith("src/") || f.includes(".test.") || f.endsWith(".ts") && !f.endsWith(".d.ts"));
  if (leaked.length) { console.error("source/test leaked into tarball: " + leaked.join(", ")); process.exit(1); }
' "$PACK_JSON"
ok "tarball carries README + compiled dist, no source/test leakage"

# ---- Python SDK (claimflow) ------------------------------------------------
echo "==> Python SDK: build + twine check"
PY_DIR="sdks/python"
(
  cd "$PY_DIR"
  rm -rf dist build ./*.egg-info
  python -m build >/dev/null 2>&1 || python3.11 -m build >/dev/null 2>&1
  # twine check validates metadata renders on PyPI (long_description, etc.).
  if command -v twine >/dev/null 2>&1; then twine check dist/*; else python -m twine check dist/*; fi
  # The wheel must contain the package modules.
  WHEEL="$(ls dist/*.whl | head -1)"
  python - "$WHEEL" <<'PY'
import sys, zipfile
names = zipfile.ZipFile(sys.argv[1]).namelist()
need = ["claimflow/__init__.py", "claimflow/client.py", "claimflow/models.py"]
missing = [n for n in need if n not in names]
if missing:
    print("missing from wheel: " + ", ".join(missing)); sys.exit(1)
# Tests must NOT be in the wheel (sdist may carry them; the installable wheel must not).
leaked = [n for n in names if n.startswith("tests/") or "/tests/" in n]
if leaked:
    print("tests leaked into wheel: " + ", ".join(leaked)); sys.exit(1)
PY
  rm -rf dist build ./*.egg-info
)
ok "wheel + sdist valid (twine check passed); wheel carries package modules, no tests"

echo ""
echo "SDK publish-readiness: OK. (Nothing was published — publish remains a manual gate.)"
