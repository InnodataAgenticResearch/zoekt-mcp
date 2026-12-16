# trivy:ignore:AVD-DS-0002 - OSS-Fuzz base-builder-python requires root to compile fuzzers into /out
FROM gcr.io/oss-fuzz-base/base-builder-python@sha256:5867ba493a4b12fc96938a23633fdd347fe06693468abc5f16b5670afe358f3d
RUN python3 -m pip install --no-cache-dir "mcp>=2.3.0,<3" "httpx>=0.28.1" "pydantic>=2.12"
COPY . $SRC/zoekt-mcp
WORKDIR $SRC/zoekt-mcp
COPY .clusterfuzzlite/build.sh $SRC/
