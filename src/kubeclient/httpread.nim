## The reader of an HTTP/1.1 answer: status line, headers, and a body that is sized by
## Content-Length, chunked, or ends where the stream ends.
##
## It is separate from the socket so that bytes from anywhere can be put through it (the fuzz
## target and the tests do). It reads from any `C` that has `buf: string`, `pos: int` and
## `fill(c: var C): bool`: `fill` appends what arrives to `buf` (and may drop what is before `pos`)
## and says false at the end of the stream. `Conn` of `transport` is one; `BytesSource` is another.
##
## Every fault of the answer is an IOError with a message that says what was wrong.
import std/strutils
import ./types

const maxHeaderBytes* = 64 * 1024
  ## The longest line of the answer (a status line, a header, a chunk size).

type
  BytesSource* = object
    ## An answer that is already in memory, handed over in pieces of `piece` bytes (0: all at once),
    ## as a socket would. The same bytes in any piece size must give the same result.
    buf*: string
    pos*: int
    data: string
    at: int
    piece: int

proc initBytesSource*(data: string; piece = 0): BytesSource =
  BytesSource(data: data, piece: piece)

proc fill*(c: var BytesSource): bool =
  if c.at >= c.data.len: return false
  if c.pos > 0:
    c.buf = c.buf[c.pos .. ^1]
    c.pos = 0
  let n = if c.piece <= 0: c.data.len - c.at else: min(c.piece, c.data.len - c.at)
  c.buf.add c.data[c.at ..< c.at + n]
  c.at += n
  true

proc cutShort(what: string): ref IOError =
  newException(IOError, "the answer was cut short (" & what & ")")

proc readLine[C](c: var C): string =
  mixin fill      # the `fill` of the caller's type, found where this is instantiated
  ## A line without its CRLF. A line longer than `maxHeaderBytes` is refused, however the bytes arrive.
  while true:
    let i = c.buf.find("\r\n", c.pos)
    if i >= 0:
      if i - c.pos > maxHeaderBytes:
        raise newException(IOError, "a line of the answer is longer than " & $maxHeaderBytes & " bytes")
      result = c.buf[c.pos ..< i]
      c.pos = i + 2
      return
    # no CRLF yet: the line is `maxHeaderBytes` at most, and one more byte may be the CR of its end
    if c.buf.len - c.pos > maxHeaderBytes + 1:
      raise newException(IOError, "a line of the answer is longer than " & $maxHeaderBytes & " bytes")
    if not c.fill(): raise cutShort("in the header")

proc readExactly[C](c: var C; n: int; into: var string) =
  mixin fill
  while c.buf.len - c.pos < n:
    if not c.fill(): raise cutShort("the body is shorter than its length")
  into.add c.buf[c.pos ..< c.pos + n]
  c.pos += n

proc readToEnd[C](c: var C; into: var string) =
  mixin fill
  while c.fill(): discard
  into.add c.buf[c.pos .. ^1]
  c.pos = c.buf.len

proc readChunked[C](c: var C; into: var string) =
  while true:
    let line = c.readLine()
    let hex = line.split(';', 1)[0].strip()
    var size: int
    try:
      if hex.len == 0 or hex.len > 15: raise newException(ValueError, "")
      size = parseHexInt(hex)
    except ValueError:
      raise newException(IOError, "a bad chunk size in the answer: " & line.substr(0, 40))
    if size == 0:
      while c.readLine().len > 0: discard     # trailers
      return
    c.readExactly(size, into)
    if c.readLine().len != 0:
      raise newException(IOError, "a chunk of the answer does not end where its size says")

proc readResponse*[C](c: var C): HttpResult =
  ## The answer: its status code and body. Raises IOError.
  while true:
    let status = c.readLine()
    # "HTTP/1.1 200 OK"; the reason may be missing
    let parts = status.split(' ', 2)
    if parts.len < 2 or not parts[0].startsWith("HTTP/1.") or parts[1].len != 3 or
        not parts[1].allCharsInSet(Digits):
      raise cutShort("status line " & status.substr(0, 40).escape)
    result.code = parseInt(parts[1])
    if result.code notin 100 .. 599:               # 1xx to 5xx are the classes of HTTP
      raise cutShort("status line " & status.substr(0, 40).escape)
    var length = -1
    var chunked = false
    while true:
      let h = c.readLine()
      if h.len == 0: break
      let colon = h.find(':')
      if colon <= 0: raise newException(IOError, "a bad header line in the answer: " & h.substr(0, 40).escape)
      let name = h[0 ..< colon].strip().toLowerAscii
      let value = h[colon + 1 .. ^1].strip()
      if name == "transfer-encoding" and value.toLowerAscii.contains("chunked"):
        chunked = true
      elif name == "content-length":
        try: length = parseInt(value)
        except ValueError: raise newException(IOError, "a bad Content-Length in the answer: " & value.escape)
        if length < 0: raise newException(IOError, "a bad Content-Length in the answer: " & value.escape)
    if result.code in 100 .. 199:
      continue                                # an interim answer; the real one follows
    if result.code in [204, 304]: return
    if chunked: c.readChunked(result.body)
    elif length >= 0: c.readExactly(length, result.body)
    else: c.readToEnd(result.body)
    return
