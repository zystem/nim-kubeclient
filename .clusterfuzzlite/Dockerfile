# The image that builds the fuzz targets of fuzz/ for ClusterFuzzLite (.github/workflows/cflite.yml).
# The base image is pinned by digest; Nim by version and SHA-256 (install_nim.py).
FROM gcr.io/oss-fuzz-base/base-builder@sha256:5c463d1f7beda285e90e62c08ac47735c4ac5032b566da2050c11e7bde28c00d
COPY .clusterfuzzlite/install_nim.py /tmp/install_nim.py
RUN ["python3", "-I", "/tmp/install_nim.py", "2.4.0", "23c1c83d9031c498a2b3ad0bce153b8905710d04eb5922cf8ebd8f9d12125743", "/opt/nim"]
ENV PATH="/opt/nim/bin:${PATH}"
COPY . $SRC/nim-kubeclient
WORKDIR $SRC/nim-kubeclient
COPY .clusterfuzzlite/build.sh $SRC/
