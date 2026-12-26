# The image that builds the fuzz targets of fuzz/ for ClusterFuzzLite (.github/workflows/cflite.yml).
# The base image is pinned by digest. Nim 2.4.0 is copied from the mirror of the official Debian image
# (ghcr.io/zystem/nim-upstream, github.com/zystem/nim-pkg), pinned by digest: nim-lang.org is not used,
# it answered 522 on 2026-12-25 and every fuzz check that downloaded Nim from it failed.
FROM gcr.io/oss-fuzz-base/base-builder@sha256:706278fb191c4ef13d1863380754356a7229a2dda98217a2f2cb75a8e930e977
COPY --from=ghcr.io/zystem/nim-upstream:2.4.0@sha256:90010b41fe07ef09c9f489062cf04e5b7cbbeeafb03d90058588deab46f2798c /opt/nim /opt/nim
ENV PATH="/opt/nim/bin:${PATH}"
COPY . $SRC/nim-kubeclient
WORKDIR $SRC/nim-kubeclient
COPY .clusterfuzzlite/build.sh $SRC/
