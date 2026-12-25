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

<!-- BEGIN SHAC_RUNTIME_MAP -->

## Runtime Capability Map

- **Minimum `shac` version (`shac.textproto`):** `0.1.64` (`allow_network: false`)
- **Declared runtime `vars`:** `automated_pr`
- **Passthrough environment:** `NIX_STORE`
- **Registered Starlark checks:** 19 total (15 unit-tested in `checks/*_test.star`)

| Check | Source | Tested | Summary |
| --- | --- | --- | --- |
| `_rel` | `shac.star` | no | Return path relative to the repository root. |
| `ruff_format` | `shac.star` | no | Enforce Python formatting with ruff format. |
| `ruff_lint` | `shac.star` | no | Enforce Python lint rules with ruff check. |
| `mypy_typecheck` | `shac.star` | no | Enforce strict Python type checking with mypy. |
| `no_secrets_or_env_files` | `checks/policy.star` | yes | Ensure no live secrets, credentials, or .env files are tracked in git. |
| `no_tracked_beads` | `checks/policy.star` | yes | Beads are local-only and must never be committed. |
| `no_unexplained_pragma_or_disable` | `checks/policy.star` | yes | Every inline exclusion (`# pragma: no cover - reason`) requires a reason comment on the same line (STANDARDS.md). |
| `no_unittest_mock_in_tests` | `checks/policy.star` | yes | Tests must use pure dependency injection and fakes, never unittest.mock (STANDARDS.md Section 1). |
| `no_heap_limit_bandaids` | `checks/policy.star` | yes | No `--max-old-space-size` workarounds in code or service units (STANDARDS.md). |
| `standards_doc_required` | `checks/policy.star` | yes | Enforce presence and section completeness of STANDARDS.md. |
| `no_deprecated_nip_io_gateway` | `checks/policy.star` | yes | Forbid retired legacy nip.io GKE Ingress endpoints; use `https://code.innodata.studio`. |
| `no_unpinned_github_actions` | `checks/policy.star` | yes | Every `uses:` in `.github/workflows/*.yml` must pin a full 40-character commit SHA. |
| `automated_pr_blast_radius` | `checks/policy.star` | yes | Block edits to workflows, governance, or Starlark policy files when `automated_pr=true`. |
| `gate_integrity_invariants` | `checks/policy.star` | yes | Block weakening of 100% coverage, Trivy hard-fail, or shac network isolation. |
| `no_npm_install_lifecycle_hooks` | `checks/policy.star` | yes | Forbid arbitrary npm install/preinstall/postinstall lifecycle hooks in package.json manifests. |
| `no_shell_true` | `checks/policy.star` | yes | Forbid `shell=True` in subprocess execution under `src/`. |
| `no_secrets_in_workflow_if_conditionals` | `checks/policy.star` | yes | Forbid `secrets.*` inside GitHub Actions `if:` expressions (rejected at workflow parse time). |
| `no_unpinned_workflow_flake_refs` | `checks/policy.star` | yes | Every `github:<owner>/<repo>` Nix flake reference in `.github/workflows/*.yml` must pin a 40-char SHA. |
| `no_internal_tracker_refs` | `checks/policy.star` | yes | Forbid internal Linear or Beads tracker IDs in public repo files. |

<!-- END SHAC_RUNTIME_MAP -->
