## The reader of an HTTP answer (kubeclient/httpread), fed from memory in pieces of any size.
import std/strutils
import unittest2
import kubeclient/[httpread, types]

proc read(data: string; piece = 0): HttpResult =
  var src = initBytesSource(data, piece)
  readResponse(src)

proc refused(data: string; piece = 0): string =
  ## The message of the IOError; "" if the answer was read.
  try: discard read(data, piece)
  except IOError as e: return e.msg

const sized = "HTTP/1.1 200 OK\r\nContent-Length: 11\r\n\r\n{\"a\":[1,2]}"
const chunked = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n7;ext=1\r\n{\"a\":[1\r\n4\r\n,2]}\r\n0\r\nX-Trailer: t\r\n\r\n"

suite "the reader of an HTTP answer":
  test "a body by Content-Length, chunked, and to the end of the stream":
    for piece in [0, 1, 5, 4096]:
      check read(sized, piece) == HttpResult(code: 200, body: "{\"a\":[1,2]}")
      check read(chunked, piece) == HttpResult(code: 200, body: "{\"a\":[1,2]}")
      check read("HTTP/1.0 200 OK\r\n\r\nrest", piece) == HttpResult(code: 200, body: "rest")
  test "an interim 1xx answer is skipped; 204 and 304 have no body":
    check read("HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 201 Created\r\nContent-Length: 2\r\n\r\n{}").code == 201
    check read("HTTP/1.1 204 No Content\r\n\r\n").body == ""
  test "the reason may be missing":
    check read("HTTP/1.1 404\r\nContent-Length: 0\r\n\r\n").code == 404
  test "a status that is not 100 to 599 with three digits is refused (found by the fuzz target, 2026-12-16)":
    for line in ["HTTP/1.1 000 OK", "HTTP/1.1 600 X", "HTTP/1.1 +20 X", "HTTP/1.1 2_0 X", "HTTP/1.1 -20 X", "HTTP/1.1 abc X"]:
      check "status line" in refused(line & "\r\nContent-Length: 0\r\n\r\n")
  test "an answer that is cut short is refused, in any piece size":
    for piece in [0, 1, 3]:
      check "cut short" in refused("HTTP/1.1", piece)
      check "cut short" in refused("HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\n{\"items\":[", piece)
      check "cut short" in refused("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nab", piece)
  test "bad headers and chunk sizes are refused":
    check "bad header" in refused("HTTP/1.1 200 OK\r\nnocolon\r\n\r\n")
    check "bad Content-Length" in refused("HTTP/1.1 200 OK\r\nContent-Length: -1\r\n\r\n")
    check "bad Content-Length" in refused("HTTP/1.1 200 OK\r\nContent-Length: 99999999999999999999\r\n\r\n")
    check "bad chunk size" in refused("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nzz\r\n")
    check "bad chunk size" in refused("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n" & repeat('f', 16) & "\r\n")
    check "does not end" in refused("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2\r\nabXX\r\n")
  test "a line longer than the limit is refused whatever the piece size; one of the limit is read":
    let ok = "HTTP/1.1 200 OK\r\nX: " & repeat('a', maxHeaderBytes - 3) & "\r\nContent-Length: 0\r\n\r\n"
    let long = "HTTP/1.1 200 OK\r\nX: " & repeat('a', maxHeaderBytes - 2) & "\r\nContent-Length: 0\r\n\r\n"
    for piece in [0, 1000, 16384, 65536]:
      check refused(ok, piece) == ""
      check "longer than" in refused(long, piece)
    check "longer than" in refused("HTTP/1.1 200 OK\r\nX: " & repeat('a', 3 * maxHeaderBytes), 1000)
