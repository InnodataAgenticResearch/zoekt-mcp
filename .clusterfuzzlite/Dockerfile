# trivy:ignore:AVD-DS-0002 - OSS-Fuzz base-builder-python requires root to compile fuzzers into /out
FROM gcr.io/oss-fuzz-base/base-builder-python@sha256:4eb7e47dca99e8881aeb3c35d54b50bdf8c44f38403ac21e4c11a3fa9b6201ef
RUN python3 -m pip install --no-cache-dir "mcp>=2.3.0,<3" "httpx>=0.28.1" "pydantic>=2.12"
COPY . $SRC/zoekt-mcp
WORKDIR $SRC/zoekt-mcp
COPY .clusterfuzzlite/build.sh $SRC/
