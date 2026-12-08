# Package
version       = "0.3.0"
author        = "Andrii Zagriadskyi"
description   = "Small Kubernetes API client for programs that run in a cluster: in-cluster config, paged list, get, create, delete"
license       = "MIT"
srcDir        = "src"
skipDirs      = @["tests", "examples"]

# Dependencies

requires "nim >= 2.2.12"
# TLS 1.3 and 1.2 on BearSSL; pinned to a commit (no release yet; 8cbe149 has the fix for -std=c99, which yyjson sets). It brings zystem/nim-bearssl (the "bearssl" package, the fork with TLS 1.3).
requires "https://github.com/zystem/nim-bearssl-tls#8cbe14967050aff0e12e480bc62a08c464a26a7d"
requires "yyjson == 1.0.0"
requires "unittest2 == 0.3.0"

# Tasks

task test, "Runs the tests and writes JUnit XML to build/test-results":
  mkDir "build/test-results"
  for t in ["t_paths", "t_client", "t_config", "t_http", "t_tls"]:
    exec "nim c -r --threads:on --mm:orc --path:src --nimcache:build/nimcache/" & t &
      " --out:build/" & t & " tests/" & t & ".nim --xml:build/test-results/" & t & ".xml"
