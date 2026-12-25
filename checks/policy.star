# zoekt-mcp repository security, secret prevention, and engineering standards policies for shac.

_CURL_PIPE_SHELL = r"curl\b[^|\n]*\|\s*(sudo\s+)?(ba|z)?sh\b"
_UNEXPLAINED_PRAGMA = r"#\s*(pragma:\s*no\s*cover|noqa(:[^\s-]+)?|type:\s*ignore(\[[^\]]+\])?)\s*$"
_UNITTEST_MOCK = r"\b(unittest\.mock|from\s+unittest\s+import\s+mock)\b"
_MAX_OLD_SPACE_SIZE = r"--max-old-space-size\b"
_DEPRECATED_ZOEKT_NIP_IO = r"136\.82\.105\.184"

_FORBIDDEN_FILES = {
    ".env": True,
    "id_ed25519": True,
    "id_rsa": True,
    "authorized_keys": True,
    "HERMES.md": True,
    ".hermes.md": True,
    "auth.json": True,
}

_STANDARDS_REQUIRED_HEADERS = [
    "# Engineering standards for agentic engineers",
    "## 1. Tests: near-100% deterministic coverage",
    "## 2. Linters are essential",
    "## 3. One command proves it",
    "## 4. Security gates: Trivy vulnerability, secret, and misconfiguration scanning",
    "## 5. Documentation is a Docusaurus site with a documented server",
    "## 6. Working rules for agents",
]

def no_secrets_or_env_files(ctx):
    """Ensure no live secrets, credentials, or .env files are tracked in git."""
    for path in ctx.scm.all_files(include_symlinks = True):
        base = path.rpartition("/")[2]
        if base in _FORBIDDEN_FILES or path.endswith(".pem") or path.endswith(".key"):
            ctx.emit.finding(
                level = "error",
                filepath = path,
                message = "Forbidden secret or credential file '%s' must never be tracked in git." % path,
            )

def no_tracked_beads(ctx):
    """Beads are local-only and must never be committed."""
    for path in ctx.scm.all_files(include_symlinks = True):
        if path.startswith(".beads/") or path.startswith(".beads."):
            ctx.emit.finding(
                level = "error",
                filepath = path,
                message = "Local beads repository (.beads/) must not be committed.",
            )

def no_unexplained_pragma_or_disable(ctx):
    """Every inline exclusion (`# pragma: no cover - reason`) requires a reason comment on the same line (STANDARDS.md)."""
    for path in ctx.scm.all_files(glob = "*.py"):
        raw = str(ctx.io.read_file(path))
        for idx, line in enumerate(raw.splitlines()):
            if ctx.re.match(_UNEXPLAINED_PRAGMA, line):
                ctx.emit.finding(
                    level = "error",
                    filepath = path,
                    line = idx + 1,
                    message = "Inline exclusion or lint disable requires a '- <reason>' comment on the same line (STANDARDS.md).",
                )

def no_unittest_mock_in_tests(ctx):
    """Tests must use pure dependency injection and fakes, never unittest.mock (STANDARDS.md Section 1)."""
    for path in ctx.scm.all_files(glob = "tests/**/*.py"):
        raw = str(ctx.io.read_file(path))
        for idx, line in enumerate(raw.splitlines()):
            if ctx.re.match(_UNITTEST_MOCK, line):
                ctx.emit.finding(
                    level = "error",
                    filepath = path,
                    line = idx + 1,
                    message = "Use injected fakes or respx instead of unittest.mock (STANDARDS.md).",
                )

def no_heap_limit_bandaids(ctx):
    """No `--max-old-space-size` workarounds in code or service units (STANDARDS.md)."""
    for path in ctx.scm.all_files(include_symlinks = True):
        if path.endswith(".md") or path.startswith("checks/"):
            continue
        raw = str(ctx.io.read_file(path))
        for idx, line in enumerate(raw.splitlines()):
            if ctx.re.match(_MAX_OLD_SPACE_SIZE, line):
                ctx.emit.finding(
                    level = "error",
                    filepath = path,
                    line = idx + 1,
                    message = "Do not inflate V8 heap limits with --max-old-space-size (STANDARDS.md).",
                )

def standards_doc_required(ctx):
    """Enforce presence and section completeness of STANDARDS.md."""
    all_files = {f: True for f in ctx.scm.all_files(include_symlinks = True)}
    if "STANDARDS.md" not in all_files:
        ctx.emit.finding(
            level = "error",
            message = "STANDARDS.md is missing from the repository.",
        )
        return
    raw = str(ctx.io.read_file("STANDARDS.md"))
    for header in _STANDARDS_REQUIRED_HEADERS:
        if raw.find(header) < 0:
            ctx.emit.finding(
                level = "error",
                filepath = "STANDARDS.md",
                message = "STANDARDS.md is missing required section '%s'." % header,
            )

def no_deprecated_nip_io_gateway(ctx):
    """Forbid retired legacy nip.io GKE Ingress endpoints; use `https://code.innodata.studio`."""
    for path in ctx.scm.all_files(include_symlinks = True):
        if path.startswith("checks/"):
            continue
        raw = str(ctx.io.read_file(path))
        for idx, line in enumerate(raw.splitlines()):
            if ctx.re.match(_DEPRECATED_ZOEKT_NIP_IO, line):
                ctx.emit.finding(
                    level = "error",
                    filepath = path,
                    line = idx + 1,
                    message = "Retired public Zoekt ingress IP (136.82.105.184) is forbidden; use https://code.innodata.studio.",
                )

def no_unpinned_github_actions(ctx):
    """Every `uses:` in `.github/workflows/*.yml` must pin a full 40-character commit SHA."""
    for path in ctx.scm.affected_files():
        if not path.startswith(".github/workflows/") or not (path.endswith(".yml") or path.endswith(".yaml")):
            continue
        lines = str(ctx.io.read_file(path)).splitlines()
        for idx, line in enumerate(lines, 1):
            m = ctx.re.match(r"^\s*-?\s*uses:\s*([^\s#]+)", line)
            if not m:
                continue
            ref = m.groups[1]
            if ref.startswith("./"):
                continue
            if not ctx.re.match(r"^[^@]+@[0-9a-f]{40}$", ref):
                ctx.emit.finding(
                    level = "error",
                    filepath = path,
                    line = idx,
                    message = "GitHub Action '%s' must be pinned to a full 40-character commit SHA." % ref,
                )

_PROTECTED_AUTOMATED_PR_EXACT_PATHS = {
    ".github/CODEOWNERS": True,
    "AGENTS.md": True,
    "SECURITY.md": True,
    "STANDARDS.md": True,
    "shac.star": True,
    "shac.textproto": True,
}

def automated_pr_blast_radius(ctx):
    """Block edits to workflows, governance, or Starlark policy files when `automated_pr=true`."""
    if ctx.vars.get("automated_pr") != "true":
        return
    for path in ctx.scm.affected_files():
        if (
            path in _PROTECTED_AUTOMATED_PR_EXACT_PATHS or
            path.startswith(".github/workflows/") or
            path.startswith("checks/")
        ):
            ctx.emit.finding(
                level = "error",
                filepath = path,
                message = "Automated PRs (automated_pr=true) must not modify protected workflow, governance, or policy file '%s'." % path,
            )

def gate_integrity_invariants(ctx):
    """Block weakening of 100% coverage, Trivy hard-fail, or shac network isolation."""
    st_shac = ctx.io.stat("shac.textproto")
    if st_shac and st_shac.is_file:
        shac_cfg = str(ctx.io.read_file("shac.textproto"))
        if ctx.re.match(r"(?m)^\s*allow_network\s*:\s*true\b", shac_cfg):
            ctx.emit.finding(
                level = "error",
                filepath = "shac.textproto",
                message = "shac.textproto must keep `allow_network: false` to preserve hermetic sandbox isolation.",
            )
    st_py = ctx.io.stat("pyproject.toml")
    if st_py and st_py.is_file:
        pyproj = str(ctx.io.read_file("pyproject.toml"))
        if not ctx.re.match(r"(?m)^\s*fail_under\s*=\s*100(\.0+)?\s*$", pyproj):
            ctx.emit.finding(
                level = "error",
                filepath = "pyproject.toml",
                message = "pyproject.toml must preserve `fail_under = 100` coverage floor.",
            )
    st_ci = ctx.io.stat(".github/workflows/ci.yml")
    if st_ci and st_ci.is_file:
        ci_yml = str(ctx.io.read_file(".github/workflows/ci.yml"))
        if "trivy-action" in ci_yml and 'exit-code: "1"' not in ci_yml and "exit-code: '1'" not in ci_yml:
            ctx.emit.finding(
                level = "error",
                filepath = ".github/workflows/ci.yml",
                message = "Trivy security gate in .github/workflows/ci.yml must preserve `exit-code: \"1\"`.",
            )

def no_npm_install_lifecycle_hooks(ctx):
    """Forbid arbitrary npm install/preinstall/postinstall lifecycle hooks in package.json manifests."""
    for path in ctx.scm.affected_files():
        if not path.endswith("package.json") or path.endswith("package-lock.json"):
            continue
        parsed = json.decode(str(ctx.io.read_file(path)))
        scripts = parsed.get("scripts") if type(parsed) == "dict" else None
        if type(scripts) != "dict":
            continue
        for forbidden in ("preinstall", "install", "postinstall", "prepublish"):
            if forbidden in scripts:
                ctx.emit.finding(
                    level = "error",
                    filepath = path,
                    message = "Forbidden npm lifecycle script '%s' in %s." % (forbidden, path),
                )

def no_shell_true(ctx):
    """Forbid `shell=True` in subprocess execution under `src/`."""
    for path in ctx.scm.affected_files():
        if not path.startswith("src/") or not path.endswith(".py"):
            continue
        lines = str(ctx.io.read_file(path)).splitlines()
        for idx, line in enumerate(lines, 1):
            if ctx.re.match(r".*\bshell\s*=\s*True\b.*", line):
                ctx.emit.finding(
                    level = "error",
                    filepath = path,
                    line = idx,
                    message = "Never invoke subprocess with shell=True; pass explicit argument lists.",
                )

def no_secrets_in_workflow_if_conditionals(ctx):
    """Forbid `secrets.*` inside GitHub Actions `if:` expressions (rejected at workflow parse time)."""
    for path in ctx.scm.affected_files():
        if not path.startswith(".github/workflows/") or not (path.endswith(".yml") or path.endswith(".yaml")):
            continue
        lines = str(ctx.io.read_file(path)).splitlines()
        for idx, line in enumerate(lines, 1):
            if ctx.re.match(r"^\s*-?\s*if:\s*.*\bsecrets\.[A-Za-z_]", line):
                ctx.emit.finding(
                    level = "error",
                    filepath = path,
                    line = idx,
                    message = "GitHub Actions forbids `secrets.*` directly in `if:` conditionals; gate on `vars.*` or job `env:` instead.",
                )


def no_unpinned_workflow_flake_refs(ctx):
    """Every `github:<owner>/<repo>` Nix flake reference in `.github/workflows/*.yml` must pin a 40-char SHA."""
    for path in ctx.scm.affected_files():
        if not path.startswith(".github/workflows/") or not (path.endswith(".yml") or path.endswith(".yaml")):
            continue
        lines = str(ctx.io.read_file(path)).splitlines()
        for idx, line in enumerate(lines, 1):
            if ctx.re.match(r"^\s*#", line):
                continue
            m = ctx.re.match(r".*(github:[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+(?:/[^\s\"'#]+)?(?:#[^\s\"']+)?).*", line)
            if not m:
                continue
            flake_ref = m.groups[1]
            if not ctx.re.match(r"^github:[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/[0-9a-f]{40}(?:#.+)?$", flake_ref):
                ctx.emit.finding(
                    level = "error",
                    filepath = path,
                    line = idx,
                    message = "Workflow Nix flake reference '%s' must pin a full 40-character commit SHA." % flake_ref,
                )


def no_internal_tracker_refs(ctx):
    """Forbid internal Linear or Beads tracker IDs in public repo files."""
    for path in ctx.scm.affected_files():
        if (
            path.startswith("checks/") or
            path.endswith(".gif") or
            path.endswith(".png") or
            path.endswith(".jpg") or
            path.endswith(".jpeg") or
            path.endswith(".ico") or
            path.endswith(".webp") or
            path.endswith(".pdf") or
            path.endswith(".woff") or
            path.endswith(".woff2")
        ):
            continue
        lines = str(ctx.io.read_file(path)).splitlines()
        for idx, line in enumerate(lines, 1):
            m = ctx.re.match(r".*\b(INN-[0-9]+|makor-(?:[a-z]*[0-9][a-z0-9]{1,4}|[a-z]{3,4}\.[0-9]+)(?:\.[0-9]+)*)\b.*", line)
            if m:
                ctx.emit.finding(
                    level = "error",
                    filepath = path,
                    line = idx,
                    message = "Do not reference internal tracker ID '%s' in public repository files." % m.groups[1],
                )


def register_policy_checks():
    for impl in [
        no_secrets_or_env_files,
        no_tracked_beads,
        no_unexplained_pragma_or_disable,
        no_unittest_mock_in_tests,
        no_shell_true,
        no_heap_limit_bandaids,
        no_deprecated_nip_io_gateway,
        standards_doc_required,
        no_unpinned_github_actions,
        automated_pr_blast_radius,
        gate_integrity_invariants,
        no_npm_install_lifecycle_hooks,
        no_secrets_in_workflow_if_conditionals,
        no_unpinned_workflow_flake_refs,
        no_internal_tracker_refs,
    ]:
        shac.register_check(impl)
