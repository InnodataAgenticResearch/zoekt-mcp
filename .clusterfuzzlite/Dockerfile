# trivy:ignore:AVD-DS-0002 - OSS-Fuzz base-builder-python requires root to compile fuzzers into /out
FROM gcr.io/oss-fuzz-base/base-builder-python@sha256:ed56c9585d45eaa8cd9bb3c42b0e4d622c2e56d7f87221a5efa238c93c5bf8b3
RUN python3 -m pip install --no-cache-dir "mcp>=2.3.0,<3" "httpx>=0.28.1" "pydantic>=2.12"
COPY . $SRC/zoekt-mcp
WORKDIR $SRC/zoekt-mcp
COPY .clusterfuzzlite/build.sh $SRC/
