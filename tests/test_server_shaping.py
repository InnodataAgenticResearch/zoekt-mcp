"""Unit tests for the response shaping helpers and MCP tools in :mod:`zoekt_mcp.server`."""

from __future__ import annotations

import base64
import json
from pathlib import Path
from typing import Any

import httpx
import respx
from mcp.server.mcpserver import MCPServer
from mcp.types import CallToolResult

from zoekt_mcp.client import DEFAULT_BACKEND_URL, ZoektClient
from zoekt_mcp.config import ZoektConfig
from zoekt_mcp.server import (
    _decode_line,
    _shape_chunk_match,
    _shape_list_result,
    _shape_search_result,
    build_server,
)


def _b64(text: str) -> str:
    return base64.b64encode(text.encode("utf-8")).decode("ascii")


def test_decode_line_handles_base64() -> None:
    assert _decode_line(_b64("def hello():")) == "def hello():"


def test_decode_line_falls_back_on_non_base64() -> None:
    assert _decode_line("plain text") == "plain text"
    assert _decode_line(123) == "123"


def test_decode_line_handles_none_and_empty() -> None:
    assert _decode_line(None) == ""
    assert _decode_line("") == ""


def test_shape_search_result_matches_live_shape() -> None:
    raw = {
        "FileCount": 1,
        "MatchCount": 2,
        "Duration": 715529,
        "Files": [
            {
                "FileName": "app.py",
                "Repository": "flask-app",
                "Language": "Python",
                "Branches": ["main"],
                "Score": 85000000010,
                "LineMatches": [
                    {
                        "LineNumber": 20,
                        "Line": _b64("def hello():"),
                        "LineStart": 459,
                        "LineEnd": 472,
                        "LineFragments": [
                            {"LineOffset": 0, "MatchLength": 3},
                            {"LineOffset": 4, "MatchLength": 5},
                        ],
                        "Before": _b64("# context before\n"),
                        "After": None,
                    }
                ],
            }
        ],
    }

    shaped = _shape_search_result("def hello", raw)

    assert shaped["query"] == "def hello"
    assert shaped["file_count"] == 1
    assert shaped["match_count"] == 2
    assert shaped["duration_ns"] == 715529
    assert len(shaped["files"]) == 1

    f = shaped["files"][0]
    assert f["repo"] == "flask-app"
    assert f["file"] == "app.py"
    assert f["language"] == "Python"
    assert f["branches"] == ["main"]

    m = f["matches"][0]
    assert m["line"] == 20
    assert m["text"] == "def hello():"
    assert m["before"] == "# context before\n"
    assert m["after"] is None
    assert m["highlights"] == [
        {"line_offset": 0, "length": 3},
        {"line_offset": 4, "length": 5},
    ]


def test_shape_search_result_prefers_chunk_matches_with_symbols() -> None:
    raw = {
        "FileCount": 1,
        "MatchCount": 2,
        "Duration": 110200,
        "Files": [
            {
                "FileName": "index.js",
                "Repository": "express-app",
                "Language": "JavaScript",
                "Branches": ["main"],
                "Score": 7901,
                "ChunkMatches": [
                    {
                        "Content": _b64("const USERS = [\n  {id: 1},\n"),
                        "ContentStart": {"ByteOffset": 264, "LineNumber": 11, "Column": 1},
                        "Ranges": [
                            {
                                "Start": {"ByteOffset": 295, "LineNumber": 11, "Column": 7},
                                "End": {"ByteOffset": 300, "LineNumber": 11, "Column": 12},
                            }
                        ],
                        "SymbolInfo": [
                            {"Sym": "USERS", "Kind": "variable", "Parent": "", "ParentKind": ""}
                        ],
                        "BestLineMatch": 11,
                        "Score": 7901,
                    }
                ],
            }
        ],
    }

    shaped = _shape_search_result("sym:users", raw)
    file = shaped["files"][0]
    assert len(file["matches"]) == 1

    match = file["matches"][0]
    assert match["line"] == 11
    assert match["start_line"] == 11
    assert "const USERS" in match["text"]
    assert match["ranges"] == [{"start_line": 11, "start_col": 7, "end_line": 11, "end_col": 12}]
    assert match["symbols"] == [{"name": "USERS", "kind": "variable", "parent": None}]


def test_shape_chunk_match_survives_missing_subfields() -> None:
    shaped = _shape_chunk_match({})
    assert shaped["line"] is None
    assert shaped["text"] == ""
    assert shaped["ranges"] == []
    assert shaped["symbols"] is None


def test_shape_search_result_tolerates_missing_fields() -> None:
    shaped = _shape_search_result("q", {})
    assert shaped == {
        "query": "q",
        "file_count": None,
        "match_count": None,
        "duration_ns": None,
        "files": [],
    }


def test_shape_list_result_matches_live_shape() -> None:
    raw = {
        "Repos": [
            {
                "Repository": {
                    "Name": "flask-app",
                    "URL": "",
                    "Source": "/tmp/flask-app",
                    "Branches": [{"Name": "main", "Version": "abc123"}],
                    "HasSymbols": True,
                },
                "IndexMetadata": {"IndexTime": "2026-04-08T15:47:31Z"},
                "Stats": {"Documents": 3},
            },
            {
                "Repository": {
                    "Name": "express-app",
                    "URL": "",
                    "Source": "/tmp/express-app",
                    "Branches": [{"Name": "main", "Version": "def456"}],
                    "HasSymbols": True,
                },
                "IndexMetadata": {"IndexTime": "2026-04-08T15:47:31Z"},
                "Stats": {"Documents": 3},
            },
        ]
    }

    shaped = _shape_list_result(raw)

    assert shaped["count"] == 2
    names = [r["name"] for r in shaped["repos"]]
    assert names == ["flask-app", "express-app"]
    assert shaped["repos"][0]["branches"] == ["main"]
    assert shaped["repos"][0]["source"] == "/tmp/flask-app"
    assert shaped["repos"][0]["has_symbols"] is True
    assert shaped["repos"][0]["index_time"] == "2026-04-08T15:47:31Z"


def test_shape_list_result_empty() -> None:
    assert _shape_list_result({}) == {"count": 0, "repos": []}


def test_shape_list_result_enriches_gateway_metadata() -> None:
    raw = {
        "Repos": [
            {"Repository": {"Name": "github.com/InnodataAgenticResearch/makor"}},
            {"Repository": {"Name": "flask-app"}},
            {"Repository": {"Name": "unmatched-repo"}},
        ]
    }
    metadata = {
        "InnodataAgenticResearch/makor": {
            "owners": [{"login": "dannyzen-innodata", "contributions": 50}],
            "pushed_at": "2026-11-27T00:00:00Z",
            "pr_open": 2,
            "pr_total": 15,
        },
        "flask-app": {
            "owners": [{"login": "alice", "contributions": 5}],
            "pushed_at": "2026-11-20T00:00:00Z",
            "pr_open": 0,
            "pr_total": 1,
        },
    }
    shaped = _shape_list_result(raw, metadata=metadata)
    assert shaped["count"] == 3
    assert shaped["repos"][0]["owners"] == [{"login": "dannyzen-innodata", "contributions": 50}]
    assert shaped["repos"][0]["pushed_at"] == "2026-11-27T00:00:00Z"
    assert shaped["repos"][0]["pr_open"] == 2
    assert shaped["repos"][0]["pr_total"] == 15
    assert shaped["repos"][1]["owners"] == [{"login": "alice", "contributions": 5}]
    assert "owners" not in shaped["repos"][2]


async def _call_tool_dict(
    mcp: MCPServer,
    name: str,
    arguments: dict[str, Any],
) -> dict[str, Any]:
    result = await mcp.call_tool(name, arguments)
    assert isinstance(result, CallToolResult)
    assert not result.is_error
    assert isinstance(result.structured_content, dict)
    return dict(result.structured_content)


@respx.mock
async def test_build_server_and_tool_execution(tmp_path: Path) -> None:
    respx.post(f"{DEFAULT_BACKEND_URL}/api/search").mock(
        return_value=httpx.Response(
            200,
            json={"Result": {"FileCount": 1, "MatchCount": 1, "Duration": 100, "Files": []}},
        )
    )
    respx.post(f"{DEFAULT_BACKEND_URL}/api/list").mock(
        return_value=httpx.Response(
            200,
            json={"List": {"Repos": [{"Repository": {"Name": "makor"}}]}},
        )
    )
    respx.get(f"{DEFAULT_BACKEND_URL}/api/repo-metadata").mock(
        return_value=httpx.Response(404, text="not found")
    )
    respx.get(f"{DEFAULT_BACKEND_URL}/print").mock(
        return_value=httpx.Response(
            200,
            text="# makor\n",
            headers={"content-type": "text/plain; charset=utf-8"},
        )
    )

    cfg = ZoektConfig(
        backend_url=DEFAULT_BACKEND_URL,
        timeout=5.0,
        auth_token="tok-123",
        auth_file=tmp_path / "auth.json",
    )
    async with ZoektClient(DEFAULT_BACKEND_URL, auth_token="tok-123") as custom_client:
        mcp = build_server(cfg, client=custom_client)
        assert isinstance(mcp, MCPServer)
        tools = {t.name: t for t in await mcp.list_tools()}
        assert set(tools.keys()) == {"search_code", "list_repos", "get_file"}

        search_res = await _call_tool_dict(
            mcp,
            "search_code",
            {"query": "def hello", "max_results": 10, "context_lines": 2},
        )
        assert search_res["file_count"] == 1

        list_all = await _call_tool_dict(mcp, "list_repos", {"filter": ""})
        assert list_all["count"] == 1

        list_bare = await _call_tool_dict(mcp, "list_repos", {"filter": "makor"})
        assert list_bare["count"] == 1

        list_prefixed = await _call_tool_dict(mcp, "list_repos", {"filter": "repo:makor"})
        assert list_prefixed["count"] == 1

        file_res = await _call_tool_dict(
            mcp,
            "get_file",
            {"repo": "makor", "path": "README.md", "branch": "HEAD"},
        )
        assert file_res["content"] == "# makor\n"

    # Also verify default client construction path in build_server
    mcp_default = build_server(cfg)
    await mcp_default.__dict__["_zoekt_client"].aclose()


@respx.mock
async def test_upstream_zoekt_shaping_skipped_stats_subrepos_and_bm25_tool(
    tmp_path: Path,
) -> None:
    raw = {
        "FileCount": 1,
        "MatchCount": 1,
        "Duration": 4200,
        "FilesSkipped": 12,
        "ShardsSkipped": 2,
        "Files": [
            {
                "FileName": "sub/lib.py",
                "Repository": "super-repo",
                "SubRepositoryName": "sub-repo",
                "Version": "deadbeef1234",
                "Language": "Python",
                "Branches": ["main"],
                "Score": 12.5,
                "ChunkMatches": [
                    {
                        "Content": _b64("sub/lib.py"),
                        "ContentStart": {"ByteOffset": 0, "LineNumber": 0, "Column": 1},
                        "FileName": True,
                        "BestLineMatch": 0,
                        "Ranges": [],
                    }
                ],
            }
        ],
    }
    shaped = _shape_search_result("file:lib.py", raw)
    assert shaped["files_skipped"] == 12
    assert shaped["shards_skipped"] == 2
    f = shaped["files"][0]
    assert f["version"] == "deadbeef1234"
    assert f["sub_repo"] == "sub-repo"
    assert f["matches"][0]["file_name_match"] is True

    search_route = respx.post(f"{DEFAULT_BACKEND_URL}/api/search").mock(
        return_value=httpx.Response(
            200,
            json={"Result": {"FileCount": 0, "MatchCount": 0, "Duration": 50, "Files": []}},
        )
    )
    cfg = ZoektConfig(
        backend_url=DEFAULT_BACKEND_URL,
        timeout=5.0,
        auth_file=tmp_path / "auth.json",
    )
    async with ZoektClient(DEFAULT_BACKEND_URL) as custom_client:
        mcp = build_server(cfg, client=custom_client)
        await _call_tool_dict(
            mcp,
            "search_code",
            {
                "query": "rank or score",
                "max_results": 20,
                "context_lines": 2,
                "bm25_scoring": True,
            },
        )
    assert b'"UseBM25Scoring":true' in search_route.calls.last.request.content


def test_renovate_docs_lockfile_and_ci_security_invariants() -> None:
    live_root = Path(__file__).resolve().parents[1]

    flake_nix = (live_root / "flake.nix").read_text(encoding="utf-8")
    assert 'nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";' in flake_nix

    renovate_cfg = json.loads((live_root / "renovate.json").read_text(encoding="utf-8"))
    assert renovate_cfg["schedule"] == ["before 5am on monday"]
    assert renovate_cfg["prHourlyLimit"] == 2
    assert renovate_cfg["minimumReleaseAge"] == "2 days"
    assert renovate_cfg["skipArtifactsUpdate"] is True
    assert renovate_cfg["lockFileMaintenance"]["skipArtifactsUpdate"] is False
    gha_rules = [
        r
        for r in renovate_cfg["packageRules"]
        if r.get("matchManagers") == ["github-actions"]
        and r.get("enabled") is True
        and r.get("groupName") == "github-actions"
        and r.get("automerge") is False
    ]
    assert len(gha_rules) == 1

    renovate_wf = (live_root / ".github" / "workflows" / "renovate.yml").read_text(encoding="utf-8")
    assert "schedule:" not in renovate_wf
    assert "workflow_dispatch:" in renovate_wf
    assert (
        "InnodataAgenticResearch/.github/.github/workflows/reusable-renovate-nix.yml@"
        in renovate_wf
    )

    dependabot_yml = (live_root / ".github" / "dependabot.yml").read_text(encoding="utf-8")
    assert dependabot_yml.count("open-pull-requests-limit: 0") == 3

    codeql_wf = (live_root / ".github" / "workflows" / "codeql.yml").read_text(encoding="utf-8")
    assert "915412ff" not in codeql_wf
    assert "536ab0cf61cdc964bbc218ac93b5274e7c297b2c" in codeql_wf

    scorecard_wf = (live_root / ".github" / "workflows" / "scorecard.yml").read_text(
        encoding="utf-8"
    )
    assert "97e0a36" not in scorecard_wf

    ci_wf = (live_root / ".github" / "workflows" / "ci.yml").read_text(encoding="utf-8")
    assert "--var=automated_pr=true" not in ci_wf

    automerge_wf = (live_root / ".github" / "workflows" / "automerge-review.yml").read_text(
        encoding="utf-8"
    )
    assert (
        "InnodataAgenticResearch/.github/.github/workflows/reusable-shac-automerge.yml@"
        in automerge_wf
    )
    assert (
        "InnodataAgenticResearch/.github/.github/workflows/reusable-automerge-queue.yml@"
        in automerge_wf
    )

    docs_pkg = json.loads((live_root / "docs" / "package.json").read_text(encoding="utf-8"))
    assert "css-what" in docs_pkg.get("overrides", {})
    assert "uuid" in docs_pkg.get("overrides", {})
    docs_lock = json.loads((live_root / "docs" / "package-lock.json").read_text(encoding="utf-8"))
    for pkg_key, pkg_meta in docs_lock.get("packages", {}).items():
        if pkg_key.endswith("node_modules/css-what"):
            ver_tuple = tuple(int(part) for part in pkg_meta["version"].split(".")[:3])
            assert ver_tuple >= (8, 1, 0), (pkg_key, pkg_meta["version"])
        elif pkg_key.endswith("node_modules/uuid"):
            ver_tuple = tuple(int(part) for part in pkg_meta["version"].split(".")[:3])
            assert ver_tuple >= (11, 1, 1), (pkg_key, pkg_meta["version"])
