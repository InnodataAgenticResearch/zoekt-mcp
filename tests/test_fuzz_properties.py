"""Deterministic property-based fuzz tests (``hypothesis``) for :mod:`zoekt_mcp`."""

from __future__ import annotations

import json
import tempfile
from pathlib import Path
from typing import Any

import httpx
from hypothesis import given, seed, settings
from hypothesis import strategies as st

from zoekt_mcp.auth import extract_foci_refresh_token, load_stored_session
from zoekt_mcp.client import _extract_error_detail, _truncate
from zoekt_mcp.config import load_config
from zoekt_mcp.server import (
    _decode_line,
    _shape_chunk_match,
    _shape_line_match,
    _shape_list_result,
    _shape_search_result,
)

_SCALAR_ST = st.none() | st.booleans() | st.integers(-10_000, 10_000) | st.text(max_size=60)
_JSON_ST: st.SearchStrategy[Any] = st.recursive(
    _SCALAR_ST,
    lambda children: (
        st.lists(children, max_size=4) | st.dictionaries(st.text(max_size=20), children, max_size=4)
    ),
    max_leaves=15,
)


@seed(2026120701)
@settings(database=None, max_examples=50, deadline=None)
@given(value=_SCALAR_ST)
def test_fuzz_decode_line_and_truncate_never_raise(value: Any) -> None:
    decoded = _decode_line(value)
    assert isinstance(decoded, str)
    truncated = _truncate(decoded, limit=32)
    assert isinstance(truncated, str)


@seed(2026120702)
@settings(database=None, max_examples=50, deadline=None)
@given(raw_bytes=st.binary(max_size=250), json_val=_JSON_ST)
def test_fuzz_auth_parsers_handle_arbitrary_bytes_and_json(
    raw_bytes: bytes,
    json_val: Any,
) -> None:
    with tempfile.TemporaryDirectory() as d:
        tmp = Path(d)
        raw_path = tmp / "raw.json"
        raw_path.write_bytes(raw_bytes)
        raw_sess = load_stored_session(raw_path)
        assert raw_sess is None or isinstance(raw_sess.session_token, str)
        raw_tok = extract_foci_refresh_token(explicit_path=raw_path)
        assert raw_tok is None or isinstance(raw_tok, str)

        json_path = tmp / "val.json"
        json_path.write_text(json.dumps(json_val), encoding="utf-8")
        res_sess = load_stored_session(json_path)
        assert res_sess is None or bool(res_sess.session_token)
        res_tok = extract_foci_refresh_token(explicit_path=json_path)
        assert res_tok is None or bool(res_tok)


@seed(2026120703)
@settings(database=None, max_examples=50, deadline=None)
@given(body=st.text(max_size=200), status=st.integers(400, 599))
def test_fuzz_extract_error_detail_never_raises(body: str, status: int) -> None:
    resp = httpx.Response(status, text=body)
    detail = _extract_error_detail(resp)
    assert isinstance(detail, str)


@seed(2026120704)
@settings(database=None, max_examples=50, deadline=None)
@given(
    query=st.text(max_size=40),
    file_name=st.text(max_size=40),
    repo_name=st.text(max_size=40),
    content=st.text(max_size=80),
    line_num=st.integers(0, 5000),
    files_skipped=st.integers(0, 100),
    shards_skipped=st.integers(0, 20),
)
def test_fuzz_response_shapers_preserve_contract(
    query: str,
    file_name: str,
    repo_name: str,
    content: str,
    line_num: int,
    files_skipped: int,
    shards_skipped: int,
) -> None:
    chunk = _shape_chunk_match(
        {
            "Content": content,
            "ContentStart": {"LineNumber": line_num},
            "BestLineMatch": line_num,
            "FileName": bool(line_num % 2),
        }
    )
    assert isinstance(chunk["text"], str)

    line_match = _shape_line_match(
        {
            "LineNumber": line_num,
            "Line": content,
            "Before": content,
            "After": None,
        }
    )
    assert isinstance(line_match["text"], str)

    shaped = _shape_search_result(
        query,
        {
            "FileCount": 1,
            "MatchCount": 1,
            "Duration": 100,
            "FilesSkipped": files_skipped,
            "ShardsSkipped": shards_skipped,
            "Files": [
                {
                    "FileName": file_name,
                    "Repository": repo_name,
                    "Language": "Python",
                    "Branches": ["main"],
                    "ChunkMatches": [{"Content": content}],
                }
            ],
        },
    )
    assert shaped["query"] == query
    assert len(shaped["files"]) == 1

    listed = _shape_list_result(
        {
            "Repos": [
                {
                    "Repository": {
                        "Name": repo_name,
                        "Branches": [{"Name": "main"}],
                    }
                }
            ]
        }
    )
    assert listed["count"] == 1


@seed(2026120705)
@settings(database=None, max_examples=40, deadline=None)
@given(
    subcmd=st.sampled_from(["", "serve", "login", "status", "logout"]),
    url=st.text(min_size=1, max_size=60).filter(lambda s: not s.startswith("-")),
    timeout=st.floats(min_value=0.1, max_value=300.0, allow_nan=False, allow_infinity=False),
    no_browser=st.booleans(),
)
def test_fuzz_load_config_roundtrips_cli_flags(
    subcmd: str,
    url: str,
    timeout: float,
    no_browser: bool,
) -> None:
    argv: list[str] = []
    if subcmd:
        argv.append(subcmd)
    argv.extend(["--zoekt-url", url, "--timeout", str(timeout)])
    if no_browser:
        argv.append("--no-browser")
    cfg = load_config(argv)
    assert cfg.backend_url == url
    assert cfg.no_browser is no_browser
    assert cfg.subcommand == (subcmd or "serve")
