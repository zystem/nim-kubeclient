## What every fuzz target of this package shares: the entry point that libFuzzer calls, and the way
## a target says "this is a fault". Included first by a target, which defines `fuzzOne(data: string)`.
##
## A target's verdict is only two things: it returns, or it aborts. A Nim exception that the
## target did not expect (an IndexDefect, a ValueError, ...) is a fault of the code under test,
## so it is written to stderr and the process aborts: libFuzzer then saves the input.

proc fuzzOne(data: string)   # the target defines it

proc NimMain() {.importc.}
proc cAbort() {.importc: "abort", header: "<stdlib.h>", noreturn.}

var started = false

proc fault*(msg: string) {.noreturn.} =
  stderr.writeLine "FAULT: " & msg
  stderr.flushFile
  cAbort()

proc LLVMFuzzerTestOneInput(data: ptr UncheckedArray[byte]; size: csize_t): cint {.exportc: "LLVMFuzzerTestOneInput".} =
  if not started:
    NimMain()
    started = true
  var s = newString(int(size))
  if size > 0:
    copyMem(addr s[0], data, int(size))
  try:
    fuzzOne(s)
  except Exception as e:
    fault("unexpected " & $e.name & ": " & e.msg)
  0
