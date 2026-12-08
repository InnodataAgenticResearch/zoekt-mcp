#!/bin/bash -eu
SITE_PACKAGES="$(python3 -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])')"
cp -r "$SRC/zoekt-mcp/src/zoekt_mcp" "$SITE_PACKAGES/"
for fuzzer in $SRC/zoekt-mcp/.clusterfuzzlite/fuzz_*.py; do
  compile_python_fuzzer "$fuzzer"
done
