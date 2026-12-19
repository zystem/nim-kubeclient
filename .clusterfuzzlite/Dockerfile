# The image that builds the fuzz targets of fuzz/ for ClusterFuzzLite (.github/workflows/cflite.yml).
# The base image is pinned by digest; Nim by version and SHA-256 (install_nim.py).
FROM gcr.io/oss-fuzz-base/base-builder@sha256:706278fb191c4ef13d1863380754356a7229a2dda98217a2f2cb75a8e930e977
COPY .clusterfuzzlite/install_nim.py /tmp/install_nim.py
RUN ["python3", "-I", "/tmp/install_nim.py", "2.4.0", "23c1c83d9031c498a2b3ad0bce153b8905710d04eb5922cf8ebd8f9d12125743", "/opt/nim"]
ENV PATH="/opt/nim/bin:${PATH}"
COPY . $SRC/nim-kubeclient
WORKDIR $SRC/nim-kubeclient
COPY .clusterfuzzlite/build.sh $SRC/
