## Fuzz target: the reader of an HTTP answer (`readResponse`). The bytes are what a server (or
## something on the way to it) sent back.
##
## It checks, besides "no crash": the only exception is IOError with a message; the status code
## is 200 to 599 (an interim 1xx answer is skipped); the body is not longer
## than the input; and the same bytes handed over in pieces of 1, 13 and 1000 bytes give exactly
## the same result as all at once (a socket delivers in any size, so the answer must not depend on it).
import std/strutils
include harness
import ../src/kubeclient/[httpread, types]

proc outcome(data: string; piece: int): string =
  var src = initBytesSource(data, piece)
  try:
    let r = readResponse(src)
    if r.code < 200 or r.code > 599: fault("a status code of " & $r.code)
    if r.body.len > data.len: fault("a body of " & $r.body.len & " bytes from " & $data.len & " bytes")
    "ok " & $r.code & " " & r.body.escape
  except IOError as e:
    if e.msg.len == 0: fault("an IOError with no message")
    "error " & e.msg

proc fuzzOne(data: string) =
  let whole = outcome(data, 0)
  for piece in [1, 13, 1000]:
    if piece == 1 and data.len > 1024: continue     # one byte at a time is slow on a long input
    let other = outcome(data, piece)
    if other != whole:
      fault("pieces of " & $piece & " bytes give " & other.substr(0, 200) & " but all at once gives " & whole.substr(0, 200))
