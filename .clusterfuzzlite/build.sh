#!/bin/sh -eu
# ClusterFuzzLite asks for a shell script; the work is in tools/clusterfuzzlite.py.
cd "${SRC:?}/nim-kubeclient" || exit 1
exec python3 -I tools/clusterfuzzlite.py build
