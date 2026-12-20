# Package
version       = "0.5.1"
author        = "Andrii Zagriadskyi"
description   = "Small Kubernetes API client: in-cluster config or a kubeconfig (token or client certificate), paged list, get, create, replace, patch, server-side apply, delete"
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
  for t in ["t_paths", "t_client", "t_config", "t_http", "t_tls", "t_kubeconfig", "t_httpread", "t_threads"]:
    exec "nim c -r --threads:on --mm:orc --path:src --nimcache:build/nimcache/" & t &
      " --out:build/" & t & " tests/" & t & ".nim --xml:build/test-results/" & t & ".xml"

task asan, "Runs the tests under AddressSanitizer, UndefinedBehaviorSanitizer and LeakSanitizer; JUnit XML in build/asan-results":
  # vm.mmap_rnd_bits must be 28 or lower, or an old libasan crashes at start: tools/check_mmap_rnd.py
  # checks it (the CI job runs it before this task; run it yourself on any other machine).
  # -d:useMalloc: Nim's own allocator would hide a leak from LeakSanitizer.
  putEnv("ASAN_OPTIONS", "detect_leaks=1:strict_string_checks=1:halt_on_error=1")
  putEnv("UBSAN_OPTIONS", "print_stacktrace=1:halt_on_error=1")
  mkDir "build/asan-results"
  for t in ["t_paths", "t_client", "t_config", "t_http", "t_tls", "t_kubeconfig", "t_httpread", "t_threads"]:
    exec "nim c -r --threads:on --mm:orc -d:useMalloc --debugger:native " &
      "--passC:-fsanitize=address,undefined --passL:-fsanitize=address,undefined " &
      "--passC:-fno-sanitize-recover=undefined --path:src --nimcache:build/nimcache/asan_" & t &
      " --out:build/asan_" & t & " tests/" & t & ".nim --xml:build/asan-results/" & t & ".xml"

task tsan, "Runs the tests under ThreadSanitizer; JUnit XML in build/tsan-results":
  # t_threads is the test that has threads (a client for each); the others are single-threaded and
  # run here so that the one-thread paths are covered too. The same vm.mmap_rnd_bits limit as for asan.
  putEnv("TSAN_OPTIONS", "halt_on_error=1:second_deadlock_stack=1")
  mkDir "build/tsan-results"
  for t in ["t_paths", "t_client", "t_config", "t_http", "t_tls", "t_kubeconfig", "t_httpread", "t_threads"]:
    exec "nim c -r --threads:on --mm:orc -d:useMalloc --debugger:native " &
      "--passC:-fsanitize=thread --passL:-fsanitize=thread --path:src --nimcache:build/nimcache/tsan_" & t &
      " --out:build/tsan_" & t & " tests/" & t & ".nim --xml:build/tsan-results/" & t & ".xml"

task lint, "Static checks: nim check with the useful warnings as errors, and the style check; JUnit XML in build/lint-results/":
  exec "python3 -I tools/lint.py"

task coverage, "Line coverage of src/ by every test program (fails below 80 %); JUnit XML in build/coverage-results/":
  exec "python3 -I tools/coverage.py run --min 80"

task fuzz, "Builds the fuzz targets (clang, libFuzzer, ASan, UBSan) and fuzzes the targets for 180 seconds in all (60 each); JUnit XML in build/fuzz-results/":
  exec "python3 -I tools/fuzz.py --seconds 180 --corpus build/fuzz/corpus --crashes build/fuzz/crashes --junit build/fuzz-results/fuzz.xml"
