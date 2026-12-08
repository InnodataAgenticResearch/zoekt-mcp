#!/usr/bin/python3
"""Atheris ClusterFuzzLite target for zoekt-mcp parsers and response shapers."""

import sys
import tempfile
from pathlib import Path

import atheris

with atheris.instrument_imports():
    import httpx

    from zoekt_mcp.auth import extract_foci_refresh_token, load_stored_session
    from zoekt_mcp.client import _extract_error_detail, _truncate
    from zoekt_mcp.server import (
        _decode_line,
        _shape_chunk_match,
        _shape_line_match,
        _shape_list_result,
        _shape_search_result,
    )


def TestOneInput(data: bytes) -> None:
    fdp = atheris.FuzzedDataProvider(data)
    text = fdp.ConsumeUnicodeNoSurrogates(256)
    _decode_line(text)
    _truncate(text, limit=64)
    _extract_error_detail(httpx.Response(500, text=text))
    _shape_chunk_match({"Content": text, "ContentStart": {"LineNumber": 1}})
    _shape_line_match({"LineNumber": 1, "Line": text, "Before": text})
    _shape_search_result(
        text,
        {
            "FileCount": 1,
            "MatchCount": 1,
            "Duration": 10,
            "Files": [{"FileName": text, "Repository": text, "ChunkMatches": [{"Content": text}]}],
        },
    )
    _shape_list_result({"Repos": [{"Repository": {"Name": text}}]})
    with tempfile.TemporaryDirectory() as d:
        p = Path(d) / "tok.json"
        p.write_bytes(fdp.ConsumeBytes(256))
        load_stored_session(p)
        extract_foci_refresh_token(explicit_path=p)


def main() -> None:
    atheris.Setup(sys.argv, TestOneInput)
    atheris.Fuzz()


if __name__ == "__main__":
    main()
