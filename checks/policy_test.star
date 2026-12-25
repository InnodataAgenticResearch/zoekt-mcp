# Unit tests for checks/policy.star (`shac test`).

load(
    "//checks/policy.star",
    "automated_pr_blast_radius",
    "gate_integrity_invariants",
    "no_deprecated_nip_io_gateway",
    "no_heap_limit_bandaids",
    "no_npm_install_lifecycle_hooks",
    "no_secrets_in_workflow_if_conditionals",
    "no_secrets_or_env_files",
    "no_shell_true",
    "no_tracked_beads",
    "no_unexplained_pragma_or_disable",
    "no_unittest_mock_in_tests",
    "no_unpinned_github_actions",
    "standards_doc_required",
    "no_unpinned_workflow_flake_refs",
    "no_internal_tracker_refs",
)

def test_no_tracked_beads():
    res = testing.run(no_tracked_beads, files = {
        ".beads/issues.jsonl": "{}\n",
        ".beads.lock": "",
        "README.md": "ok\n",
    })
    asserts.eq(sorted([f.filepath for f in res.findings]), [".beads.lock", ".beads/issues.jsonl"])

def test_no_secrets_or_env_files():
    res = testing.run(no_secrets_or_env_files, files = {
        ".env": "SECRET=1\n",
        "auth.json": "{}\n",
        "keys/id_ed25519": "priv\n",
        "tls/server.pem": "cert\n",
    })
    asserts.eq(
        sorted([f.filepath for f in res.findings]),
        [".env", "auth.json", "keys/id_ed25519", "tls/server.pem"],
    )

def test_no_unexplained_pragma_or_disable():
    res = testing.run(no_unexplained_pragma_or_disable, files = {
        "src/zoekt_mcp/bad.py": "if __name__ == '__main__':  # pragma: no cover\n",
        "src/zoekt_mcp/good.py": "if __name__ == '__main__':  # pragma: no cover - module entrypoint\n",
    })
    asserts.eq([(f.filepath, f.line) for f in res.findings], [("src/zoekt_mcp/bad.py", 1)])

def test_no_unittest_mock_in_tests():
    res = testing.run(no_unittest_mock_in_tests, files = {
        "tests/test_bad.py": "from unittest import mock\n",
        "tests/test_good.py": "import respx\n",
    })
    asserts.eq([(f.filepath, f.line) for f in res.findings], [("tests/test_bad.py", 1)])

def test_no_heap_limit_bandaids():
    flag = "--max-old-" + "space-size=8192"
    res = testing.run(no_heap_limit_bandaids, files = {
        "systemd/bad.service": "Environment=\"NODE_OPTIONS=" + flag + "\"\n",
        "README.md": "Never use " + flag + "\n",
    })
    asserts.eq([(f.filepath, f.line) for f in res.findings], [("systemd/bad.service", 1)])

def test_standards_doc_required():
    res = testing.run(standards_doc_required, files = {
        "STANDARDS.md": "# Engineering standards\n",
    })
    asserts.eq(len(res.findings), 7)

def test_no_deprecated_nip_io_gateway():
    old_ip = "136.82." + "105.184"
    res = testing.run(no_deprecated_nip_io_gateway, files = {
        "README.md": "https://" + old_ip + ".nip.io\n",
        "docs/content/intro.md": "https://code.innodata.studio\n",
        "checks/policy_test.star": old_ip + "\n",
    })
    asserts.eq([(f.filepath, f.line) for f in res.findings], [("README.md", 1)])

def test_no_unpinned_github_actions():
    bad = testing.run(no_unpinned_github_actions, files = {
        ".github/workflows/ci.yml": "steps:\n  - uses: actions/checkout@v4\n",
    })
    asserts.eq(len(bad.findings), 1)

    good = testing.run(no_unpinned_github_actions, files = {
        ".github/workflows/ci.yml": (
            "steps:\n" +
            "  - uses: actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4\n" +
            "  - uses: ./local-action\n"
        ),
    })
    asserts.eq(good.findings, ())

def test_automated_pr_blast_radius():
    blocked = testing.run(
        automated_pr_blast_radius,
        files = {
            ".github/workflows/ci.yml": "name: CI\n",
            "AGENTS.md": "# touched\n",
            "checks/policy.star": "# touched\n",
            "STANDARDS.md": "# touched\n",
            "uv.lock": "version = 1\n",
        },
        vars = {"automated_pr": "true"},
    )
    asserts.eq(
        sorted([f.filepath for f in blocked.findings]),
        [".github/workflows/ci.yml", "AGENTS.md", "STANDARDS.md", "checks/policy.star"],
    )

    allowed_bot = testing.run(
        automated_pr_blast_radius,
        files = {
            "flake.lock": "{}\n",
            "docs/package-lock.json": "{}\n",
            "uv.lock": "version = 1\n",
        },
        vars = {"automated_pr": "true"},
    )
    asserts.eq(allowed_bot.findings, ())

    human_pr = testing.run(
        automated_pr_blast_radius,
        files = {".github/workflows/ci.yml": "name: CI\n"},
        vars = {"automated_pr": "false"},
    )
    asserts.eq(human_pr.findings, ())

def test_gate_integrity_invariants():
    bad = testing.run(gate_integrity_invariants, files = {
        "shac.textproto": "allow_network: true\n",
        "pyproject.toml": "[tool.coverage.report]\nfail_under = 80\n",
        ".github/workflows/ci.yml": "uses: aquasecurity/trivy-action@abc\nwith:\n  exit-code: \"0\"\n",
    })
    asserts.eq(len(bad.findings), 3)

    good = testing.run(gate_integrity_invariants, files = {
        "shac.textproto": "allow_network: false\n",
        "pyproject.toml": "[tool.coverage.report]\nfail_under = 100\n",
        ".github/workflows/ci.yml": "uses: aquasecurity/trivy-action@abc\nwith:\n  exit-code: \"1\"\n",
    })
    asserts.eq(good.findings, ())

def test_no_npm_install_lifecycle_hooks():
    bad = testing.run(no_npm_install_lifecycle_hooks, files = {
        "docs/package.json": "{\"scripts\":{\"build\":\"docusaurus build\",\"postinstall\":\"curl evil\"}}\n",
    })
    asserts.eq(len(bad.findings), 1)

    good = testing.run(no_npm_install_lifecycle_hooks, files = {
        "docs/package.json": "{\"scripts\":{\"build\":\"docusaurus build\"}}\n",
    })
    asserts.eq(good.findings, ())

def test_no_secrets_in_workflow_if_conditionals():
    bad = testing.run(no_secrets_in_workflow_if_conditionals, files = {
        ".github/workflows/renovate.yml": (
            "jobs:\n  j:\n    if: secrets.JOB_KEY != ''\n" +
            "    steps:\n      - if: vars.APP_ID != '' && secrets.APP_KEY != ''\n"
        ),
    })
    asserts.eq(len(bad.findings), 2)

    good = testing.run(no_secrets_in_workflow_if_conditionals, files = {
        ".github/workflows/renovate.yml": "steps:\n  - if: vars.APP_ID != ''\n",
    })
    asserts.eq(good.findings, ())

def test_no_shell_true():
    bad = testing.run(no_shell_true, files = {
        "src/zoekt_mcp/bad.py": "subprocess.run(cmd, shell=True)\n",
    })
    asserts.eq(len(bad.findings), 1)

    good = testing.run(no_shell_true, files = {
        "src/zoekt_mcp/good.py": "subprocess.run(cmd, check=False)\n",
    })
    asserts.eq(good.findings, ())


def test_no_unpinned_workflow_flake_refs():
    """no_unpinned_workflow_flake_refs flags violations and passes clean fixtures."""
    bad = testing.run(
        no_unpinned_workflow_flake_refs,
        files = {
            '.github/workflows/ci.yml': 'steps:\n  - run: nix build github:InnodataAgenticResearch/shac-mcp#shac-mcp\n'
        },
    )
    asserts.eq(len(bad.findings) > 0, True)
    clean = testing.run(
        no_unpinned_workflow_flake_refs,
        files = {
            '.github/workflows/ci.yml': 'steps:\n  - run: nix build github:InnodataAgenticResearch/shac-mcp/16242a8bcc7017c55e1f2bdb73002a646172e805#shac-mcp\n'
        },
    )
    asserts.eq(clean.findings, ())


def test_no_internal_tracker_refs():
    """no_internal_tracker_refs flags violations and passes clean fixtures."""
    bad = testing.run(
        no_internal_tracker_refs,
        files = {
            'README.md': 'Resolved via INN-1346.\n'
        },
    )
    asserts.eq(len(bad.findings) > 0, True)
    clean = testing.run(
        no_internal_tracker_refs,
        files = {
            'README.md': 'Resolved via upstream issue #42.\n'
        },
    )
    asserts.eq(clean.findings, ())
