# Package
version       = "0.3.0"
author        = "Andrii Zagriadskyi"
description   = "Small Kubernetes API client for programs that run in a cluster: in-cluster config, paged list, get, create, delete"
license       = "MIT"
srcDir        = "src"
skipDirs      = @["tests", "examples"]

# Dependencies

requires "nim >= 2.2.12"
# TLS 1.3 and 1.2 on BearSSL: bearssl_tls 0.1.3, pinned to its commit, the same one nimgrpc 0.10.0 pins (one program cannot hold two commits of one package). It brings zystem/nim-bearssl 0.3.1.4 (the "bearssl" package, the fork with TLS 1.3).
requires "https://github.com/zystem/nim-bearssl-tls#411348fc98657ac273338b5606151228d5ab35ec"
requires "yyjson == 1.0.0"
requires "unittest2 == 0.3.0"

# Tasks

task test, "Runs the tests and writes JUnit XML to build/test-results":
  mkDir "build/test-results"
  for t in ["t_paths", "t_client", "t_config", "t_http", "t_tls"]:
    exec "nim c -r --threads:on --mm:orc --path:src --nimcache:build/nimcache/" & t &
      " --out:build/" & t & " tests/" & t & ".nim --xml:build/test-results/" & t & ".xml"
