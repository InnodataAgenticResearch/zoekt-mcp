# AGENTS.md — Agentic Engineering Guide for `zoekt-mcp`

> **Authority Invariant:** The agent may change its working environment. It may never change the authority governing that environment.

This file is the canonical instruction contract for coding, review, and release agents operating in `zoekt-mcp`. It pairs with [`STANDARDS.md`](STANDARDS.md) and the org-wide [`InnodataAgenticResearch` Open-Source Engineering Standards](https://github.com/InnodataAgenticResearch/.github/blob/main/OSS_STANDARDS.md). (`HERMES.md` and `.hermes.md` are forbidden by `checks/policy.star` so agent instructions never split or shadow.)

## 1. Repository Map

- `src/zoekt_mcp/server.py` — MCP Python SDK v2 (`MCPServer`) stdio server exposing `search_code`, `list_repos`, and `get_file`.
- `src/zoekt_mcp/client.py` — Async `httpx` client for Zoekt `/api/search`, `/api/list`, `/print`, and `/api/repo-metadata`.
- `src/zoekt_mcp/auth.py` — Microsoft 365 FOCI / device-code gateway authentication (`zoekt-mcp login`, `status`, `logout`).
- `src/zoekt_mcp/config.py` & `src/zoekt_mcp/__main__.py` — CLI entrypoint and environment configuration.
- `tests/` — Deterministic unit (`test_client_unit.py`, `test_server_shaping.py`), seeded Hypothesis property-fuzz (`test_fuzz_properties.py`), and live E2E (`test_integration.py`) suites.
- `checks/policy.star` & `checks/policy_test.star` — Dogfooded `shac` policy rules and `testing.run(...)` unit tests.
- `docs/` — Strict Docusaurus 3 documentation site (`onBrokenLinks: 'throw'`).
- `flake.nix`, `justfile`, `nix/` — Hermetic Nix build, devShell, checks, and Ubuntu 24.04+ AppArmor `nsjail` fallback patch.

## 2. Hard Invariants (Never Weaken)

1. **100.00% Deterministic Line & Branch Coverage:**
   - Enforced on every run (`pytest -p randomly ... --cov=zoekt_mcp --cov-branch --cov-fail-under=100`), executed twice in random order.
   - Zero `unittest.mock`; inject fakes or `respx` HTTP transports. No real network I/O, wall clock, or sleeps in unit tests.
   - Any `# pragma: no cover`, `# noqa`, or `# type: ignore` requires `- <reason>` on the same line.
2. **Strict Linting, Typing & Markdown Gates:**
   - `ruff format --check src tests`, `ruff check src tests`, `mypy --strict`, `pymarkdown scan`, `shac test`, `shac check --all`, and strict Docusaurus build (`docs/`).
3. **Security & Supply-Chain Boundaries:**
   - Never invoke subprocess with `shell=True` under `src/` (`no_shell_true`).
   - Every GitHub Action in `.github/workflows/*.yml` must pin a full 40-character commit SHA (`persist-credentials: false` on checkouts), with zero `secrets.*` in workflow `if:` conditionals.
   - Keep `allow_network: false` in `shac.textproto`, `exit-code: "1"` on Trivy (`vuln,secret,misconfig`), and forbid npm lifecycle scripts (`preinstall`, `install`, `postinstall`, `prepublish`) in `package.json`.
   - Never track secrets, `.env`, `auth.json`, private keys, `.beads/`, or `--max-old-space-size` workarounds.
4. **Incident-to-Policy Ratchet:**
   - Every bug fix lands with a regression test that failed before the fix.
   - Whenever a failure class should never recur, encode it as a `shac` check in `checks/policy.star` with a `testing.run(...)` test in `checks/policy_test.star`.

## 3. Verification Gate (One Command Proves It)

Before opening or approving any PR, run:

```bash
nix flake check -L
```

Or via `just`:

```bash
just check
```

Both execute `shac test`, `shac check --all`, `shac-mcp-smoke`, `ruff`, `mypy --strict`, 2x randomized 100%-coverage `pytest`, and the hermetic Docusaurus 3 docs build.
