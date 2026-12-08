#!/usr/bin/env bash
#
# Renovate postUpgradeTask for zoekt-mcp:
# 1. Refreshes flake.lock and recomputes Go vendorHash in nix/shac.nix (via Mic92/nix-update
#    or Nix fixed-output hash mismatch extraction) when shac-src or nixpkgs updates.
# 2. Recomputes npmDeps.hash in flake.nix when docs/package-lock.json updates.
# 3. Refreshes uv.lock when pyproject.toml updates.
# 4. Enforces deterministic shac test + shac check --all --var=automated_pr=true via Nix.

set -euo pipefail

nix flake update --commit-lock-file=false

if ! nix build .#shac --no-link >/dev/null 2>build_shac.err; then
  nix run github:Mic92/nix-update -- --flake shac --version=skip 2>/dev/null || true
  if ! nix build .#shac --no-link >/dev/null 2>build_shac.err; then
    GOT_HASH="$(sed -n 's/.*got:[[:space:]]*\(sha256-[A-Za-z0-9+/=]*\).*/\1/p' build_shac.err | tail -n 1)"
    if [[ -z "${GOT_HASH}" ]]; then
      cat build_shac.err >&2
      rm -f build_shac.err
      exit 1
    fi
    python3 - "${GOT_HASH}" <<'PY'
import pathlib, re, sys
new_hash = sys.argv[1]
p = pathlib.Path("nix/shac.nix")
text = p.read_text(encoding="utf-8")
updated, count = re.subn(r'vendorHash\s*=\s*"sha256-[^"]+";', f'vendorHash = "{new_hash}";', text, count=1)
if count != 1:
    raise SystemExit("Failed to update vendorHash in nix/shac.nix")
p.write_text(updated, encoding="utf-8")
PY
  fi
fi
rm -f build_shac.err

if ! nix build .#docs --no-link >/dev/null 2>build_docs.err; then
  GOT_NPM_HASH="$(sed -n 's/.*got:[[:space:]]*\(sha256-[A-Za-z0-9+/=]*\).*/\1/p' build_docs.err | tail -n 1)"
  if [[ -z "${GOT_NPM_HASH}" ]]; then
    cat build_docs.err >&2
    rm -f build_docs.err
    exit 1
  fi
  python3 - "${GOT_NPM_HASH}" <<'PY'
import pathlib, re, sys
new_hash = sys.argv[1]
p = pathlib.Path("flake.nix")
text = p.read_text(encoding="utf-8")
updated, count = re.subn(r'hash\s*=\s*"sha256-[^"]+";', f'hash = "{new_hash}";', text, count=1)
if count != 1:
    raise SystemExit("Failed to update npmDeps.hash in flake.nix")
p.write_text(updated, encoding="utf-8")
PY
  nix build .#docs --no-link >/dev/null
fi
rm -f build_docs.err

if command -v uv >/dev/null 2>&1; then
  uv lock
fi

nix build .#zoekt-mcp --no-link >/dev/null
nix develop -c shac test
nix develop -c shac check --all --var=automated_pr=true
