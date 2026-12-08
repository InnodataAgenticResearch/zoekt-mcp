# Security Policy

## Supported Versions

Security fixes are applied to the latest `0.4.x` release line on `main`.

## Security Controls & Architecture

`zoekt-mcp` exposes Sourcegraph Zoekt code search over stdio MCP (`MCPServer`) and supports optional Microsoft 365 FOCI / device-code session exchange for authenticated Zoekt web gateways:

1. **Credential Isolation (`~/.config/zoekt-mcp/auth.json`):**
   - Persisted gateway session tokens are written with `0600` file permissions outside repository worktrees.
   - Repository Starlark policy (`checks/policy.star`) and Trivy secret scanning fail closed if `.env`, `auth.json`, or private key artifacts appear in tracked files.
2. **SSO HTML Masquerade Protection (`ZoektClient.get_file`):**
   - Raw file fetches (`/print?format=raw`) inspect HTTP status codes and `Content-Type` headers so HTML SSO login redirects are rejected as `401` errors instead of being returned to agents as source code.
3. **Context-Window & Supply-Chain Boundaries:**
   - Search result counts (`MAX_RESULTS_CEILING = 500`) and context lines (`CONTEXT_LINES_CEILING = 20`) are bounded server-side.
   - GitHub Actions workflows enforce full 40-character commit-SHA action pinning, Trivy `CRITICAL,HIGH` scanning, CodeQL analysis, ClusterFuzzLite + Hypothesis fuzzing, and signed SLSA/Sigstore release artifacts.

## Reporting a Vulnerability

Please report security vulnerabilities privately via [GitHub Security Advisories](https://github.com/InnodataAgenticResearch/zoekt-mcp/security/advisories/new) on `InnodataAgenticResearch/zoekt-mcp` rather than opening a public issue. Include reproduction steps and affected versions.
