# trivy:ignore:AVD-DS-0002 - OSS-Fuzz base-builder-python requires root to compile fuzzers into /out
FROM gcr.io/oss-fuzz-base/base-builder-python@sha256:30ece0bc85d3fb059d89931e509c5e3b367434de2fa69a23d83eed61e44fe6f6
RUN python3 -m pip install --no-cache-dir "mcp>=2.3.0,<3" "httpx>=0.28.1" "pydantic>=2.12"
COPY . $SRC/zoekt-mcp
WORKDIR $SRC/zoekt-mcp
COPY .clusterfuzzlite/build.sh $SRC/
