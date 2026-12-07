# Package
version       = "0.2.1"
author        = "Andrii Zagriadskyi"
description   = "Small Kubernetes API client for programs that run in a cluster: in-cluster config, paged list, get, create, delete"
license       = "MIT"
srcDir        = "src"
skipDirs      = @["tests", "examples"]

# Dependencies

requires "nim >= 2.2.0"
requires "yyjson == 1.0.0"
requires "unittest2 == 0.3.0"

# Tasks

task test, "Runs the tests and writes JUnit XML to build/test-results":
  mkDir "build/test-results"
  for t in ["t_paths", "t_client", "t_config", "t_http"]:
    exec "nim c -r -d:ssl --threads:on --mm:orc --path:src --nimcache:build/nimcache/" & t &
      " --out:build/" & t & " tests/" & t & ".nim --xml:build/test-results/" & t & ".xml"
