# The image that builds the fuzz targets of fuzz/ for ClusterFuzzLite (.github/workflows/cflite.yml).
# The base image is pinned by digest. Nim 2.4.0 is copied from the mirror of the official Debian image
# (ghcr.io/zystem/nim-upstream, github.com/zystem/nim-pkg), pinned by digest: nim-lang.org is not used,
# it answered 522 on 2026-12-25 and every fuzz check that downloaded Nim from it failed.
FROM gcr.io/oss-fuzz-base/base-builder@sha256:08dbf6ba37fc7079a554546bf74df8a07e4ebf51365a565ec52e4f237f64b07d
COPY --from=ghcr.io/zystem/nim-upstream:2.4.4@sha256:b1a122dab489df93c0d16aaf3875933f756f8241e3e4932296d7727b26b0a127 /opt/nim /opt/nim
ENV PATH="/opt/nim/bin:${PATH}"
COPY . $SRC/nim-kubeclient
WORKDIR $SRC/nim-kubeclient
COPY .clusterfuzzlite/build.sh $SRC/
