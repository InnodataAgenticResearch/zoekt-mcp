#!/usr/bin/env bash
#
# Renovate postUpgradeTask for zoekt-mcp:
# 1. Refreshes shac-src / shac-mcp-src in flake.lock when flake.nix changes and recomputes
#    Go vendorHash in nix/shac.nix if needed.
# 2. Recomputes docs npmDeps.hash in flake.nix when docs/package-lock.json changes.
# 3. Refreshes uv.lock when pyproject.toml updates.
# 4. Validates candidate Nix builds and enforces shac test + diff-scoped automated_pr=true checks.

set -euo pipefail

if [[ -n "${NIX_CONFIG:-}" ]]; then
  NIX_CONFIG="$(printf '%s\nexperimental-features = nix-command flakes' "${NIX_CONFIG}")"
  export NIX_CONFIG
else
  export NIX_CONFIG="experimental-features = nix-command flakes"
fi

ERR_LOG="$(mktemp)"
cleanup() {
  rm -f "${ERR_LOG}"
}
trap cleanup EXIT

if ! git diff --quiet -- flake.nix; then
  nix flake update shac-src shac-mcp-src
fi

if ! nix build .#shac --no-link >/dev/null 2>"${ERR_LOG}"; then
  nix run github:Mic92/nix-update -- --flake shac --version=skip 2>/dev/null || true
  if ! nix build .#shac --no-link >/dev/null 2>"${ERR_LOG}"; then
    GOT_HASH="$(sed -n 's/.*got:[[:space:]]*\(sha256-[A-Za-z0-9+/=]*\).*/\1/p' "${ERR_LOG}" | tail -n 1)"
    if [[ -z "${GOT_HASH}" ]]; then
      cat "${ERR_LOG}" >&2
      exit 1
    fi
    python3 - "${GOT_HASH}" <<'PY'
import pathlib, re, sys
new_hash = sys.argv[1]
p = pathlib.Path("nix/shac.nix")
text = p.read_text(encoding="utf-8")
updated, count = re.subn(r'vendorHash\s*=\s*("sha256-[^"]+"|null);', f'vendorHash = "{new_hash}";', text, count=1)
if count != 1:
    raise SystemExit("Failed to update vendorHash in nix/shac.nix")
p.write_text(updated, encoding="utf-8")
PY
  fi
fi

# Refresh docs/package-lock.json when docs/package.json changes (skipArtifactsUpdate=true delegates lock updates here)
if ! git diff --quiet -- docs/package.json; then
  (cd docs && nix develop .. -c npm install --package-lock-only --ignore-scripts --no-audit --no-fund)
fi

# Recompute docs npmDeps.hash in flake.nix when docs/package-lock.json changes
if ! nix build .#docs --no-link >/dev/null 2>"${ERR_LOG}"; then
  python3 - <<'PY'
import pathlib, re
p = pathlib.Path("flake.nix")
fake = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
updated, count = re.subn(
    r'(npmDeps\s*=\s*pkgs\.fetchNpmDeps\s*\{[^}]*?\bhash\s*=\s*)"sha256-[^"]+"',
    rf'\1"{fake}"',
    p.read_text(encoding="utf-8"),
    count=1,
    flags=re.DOTALL,
)
if count != 1:
    raise SystemExit("Failed to set placeholder npmDeps hash in flake.nix")
p.write_text(updated, encoding="utf-8")
PY
  nix build .#docs --no-link >/dev/null 2>"${ERR_LOG}" || true
  GOT_NPM_HASH="$(sed -n 's/.*got:[[:space:]]*\(sha256-[A-Za-z0-9+/=]*\).*/\1/p' "${ERR_LOG}" | tail -n 1)"
  if [[ -z "${GOT_NPM_HASH}" ]]; then
    cat "${ERR_LOG}" >&2
    exit 1
  fi
  python3 - "${GOT_NPM_HASH}" <<'PY'
import pathlib, re, sys
new_hash = sys.argv[1]
p = pathlib.Path("flake.nix")
updated, count = re.subn(
    r'(npmDeps\s*=\s*pkgs\.fetchNpmDeps\s*\{[^}]*?\bhash\s*=\s*)"sha256-[^"]+"',
    rf'\1"{new_hash}"',
    p.read_text(encoding="utf-8"),
    count=1,
    flags=re.DOTALL,
)
if count != 1:
    raise SystemExit("Failed to update npmDeps.hash in flake.nix")
p.write_text(updated, encoding="utf-8")
PY
  nix build .#docs --no-link >/dev/null
fi

if ! git diff --quiet -- flake.nix nix/shac.nix; then
  nix develop -c nixfmt flake.nix nix/shac.nix
fi

if ! git diff --quiet -- pyproject.toml && command -v uv >/dev/null 2>&1; then
  uv lock
fi

nix build .#zoekt-mcp .#shac-mcp --no-link >/dev/null
nix develop -c shac test
if ! git diff --name-only HEAD | grep -qE '^(\.github/workflows/|checks/|shac\.star$|shac\.textproto$|AGENTS\.md$|STANDARDS\.md$|OSS_STANDARDS\.md$|SECURITY\.md$|LICENSE$|\.github/CODEOWNERS$|renovate\.json$|\.trivyignore\.yaml$)'; then
  nix develop -c shac check --diff-base=HEAD --var=automated_pr=true
fi
nix develop -c shac check --all
