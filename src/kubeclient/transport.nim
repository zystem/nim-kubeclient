## HTTP transport to the API server: HTTP/1.1 over a socket of `std/net`, TLS 1.3 or 1.2 by
## `bearssl_tls` (BearSSL). OpenSSL is not used, and `-d:ssl` is not needed.

import std/[atomics, httpcore, net, os, posix, strutils, uri]
import bearssl_tls
import ./[types, config]

const
  maxHeaderBytes = 64 * 1024
  ## Where the system's CA bundle is looked for when `caFile` is "" (`SSL_CERT_FILE` first).
  systemBundles* = ["/etc/ssl/certs/ca-certificates.crt",   # Debian, Ubuntu, Alpine
                    "/etc/pki/tls/certs/ca-bundle.crt",     # Fedora, RHEL
                    "/etc/ssl/ca-bundle.pem",               # openSUSE
                    "/etc/ssl/cert.pem"]                    # Alpine, macOS
  ## What `errorMessage` of bearssl_tls says for a session that the server closed cleanly
  ## (close_notify): BearSSL's error 0.
  cleanClose = "TLS session closed"

type
  TlsContext = object
    ## The trust anchors of one transport, used by every request it makes. Destroyed with the
    ## transport: when the client, and with it the closure of the transport, is dropped.
    conf: TlsConfig

var contextsInUse: Atomic[int]

proc `=destroy`(t: TlsContext) =
  if t.conf != nil:
    discard contextsInUse.fetchSub(1)
  `=destroy`(t.conf.addr[])

proc `=copy`(dest: var TlsContext; src: TlsContext) {.error.}
proc `=dup`(src: TlsContext): TlsContext {.error.}

proc tlsContextsInUse*(): int =
  ## How many contexts that transports made are still alive. For a test that drops a client and wants to know that its context went with it.
  contextsInUse.load

proc caBundle(caFile: string): string =
  if caFile.len > 0: return caFile
  let env = getEnv("SSL_CERT_FILE")
  if env.len > 0: return env
  for f in systemBundles:
    if fileExists(f): return f
  raise newException(KubeError, "no CA file is given and no system CA bundle was found (looked in " &
    systemBundles.join(", ") & "; set SSL_CERT_FILE)")

proc readPem(file, what: string): string =
  try: readFile(file)
  except IOError as e: raise newException(KubeError, "cannot read the " & what & " " & file & ": " & e.msg)

proc newTlsContext(cfg: ClusterConfig): TlsContext =
  ## Raises KubeError when the CA or the client identity cannot be read or is not valid.
  if cfg.caPem.len > 0 and cfg.caFile.len > 0:
    raise newException(KubeError, "both caPem and caFile are set: give one")
  if cfg.clientCertPem.len > 0 and cfg.clientCertFile.len > 0:
    raise newException(KubeError, "both clientCertPem and clientCertFile are set: give one")
  if cfg.clientKeyPem.len > 0 and cfg.clientKeyFile.len > 0:
    raise newException(KubeError, "both clientKeyPem and clientKeyFile are set: give one")
  let wantsCert = cfg.clientCertPem.len > 0 or cfg.clientCertFile.len > 0
  let wantsKey = cfg.clientKeyPem.len > 0 or cfg.clientKeyFile.len > 0
  if wantsCert != wantsKey:
    raise newException(KubeError, "a client certificate needs its private key, and a key its certificate")
  let file = if cfg.caPem.len > 0: "" else: caBundle(cfg.caFile)
  let pem = if cfg.caPem.len > 0: cfg.caPem else: readPem(file, "CA file")
  let certPem = if cfg.clientCertFile.len > 0: readPem(cfg.clientCertFile, "client certificate file") else: cfg.clientCertPem
  let keyPem = if cfg.clientKeyFile.len > 0: readPem(cfg.clientKeyFile, "client key file") else: cfg.clientKeyPem
  let conf = try: tlsClientConfig(pem, certPem, keyPem)    # TLS 1.2 and 1.3; certificates only, other PEM objects are skipped
             except TlsError as e:
               if e.msg.contains("identity"):
                 raise newException(KubeError, "the client certificate and key were refused (" & e.msg &
                   "): they must match, and the key must be RSA or ECDSA, unencrypted; Ed25519 is not supported")
               raise newException(KubeError, (if file.len > 0: "the CA file " & file else: "the CA given as text") & ": " & e.msg)
  conf.freeze()
  discard contextsInUse.fetchAdd(1)
  TlsContext(conf: conf)

# ---------------------------------------------------------------- the socket, with a timeout

type
  Conn = object
    sock: Socket
    fd: SocketHandle
    tls: TlsConn             ## nil for plain HTTP
    timeoutMs: int
    buf: string              ## plaintext read and not used yet
    pos: int
    eof: bool
    pending: seq[byte]       ## TLS records read from the socket that the engine has not taken yet

proc waitFor(c: Conn; events: cshort; what: string) =
  var p = TPollfd(fd: c.fd.cint, events: events)
  while true:
    let r = posix.poll(p.addr, 1, c.timeoutMs.cint)
    if r > 0: return                 # ready, or an error that the next call reports
    if r == 0: raise newException(IOError, what & " timed out after " & $c.timeoutMs & " ms")
    if errno != EINTR: raiseOSError(osLastError(), what)

proc sockSend(c: Conn; data: openArray[byte]) =
  var off = 0
  while off < data.len:
    c.waitFor(POLLOUT, "sending the request")
    let n = posix.send(c.fd, data[off].unsafeAddr, data.len - off, MSG_NOSIGNAL)
    if n < 0:
      if errno == EINTR: continue
      raise newException(IOError, "sending the request failed: " & osErrorMsg(osLastError()))
    off += n

proc sockRecv(c: Conn; buf: var array[16384, byte]): int =
  ## Bytes read, 0 at the end of the stream.
  while true:
    c.waitFor(POLLIN, "reading the answer")
    let n = posix.recv(c.fd, buf[0].addr, buf.len, 0)
    if n >= 0: return n
    if errno != EINTR:
      raise newException(IOError, "reading the answer failed: " & osErrorMsg(osLastError()))

# ---------------------------------------------------------------- TLS over the socket

proc sendRecords(c: Conn) =
  let r = c.tls.pullRecords()
  if r.len > 0: c.sockSend(r)

proc failed(c: Conn): ref IOError =
  newException(IOError, c.tls.errorMessage)

proc tlsReceive(c: var Conn): bool =
  ## More records from the socket into the engine. False when the socket is at its end.
  var chunk: array[16384, byte]
  let n = c.sockRecv(chunk)
  if n == 0: return false
  c.pending.add chunk.toOpenArray(0, n - 1)
  true

proc feed(c: var Conn) =
  ## Hands the engine what it will take of the records read so far.
  if c.pending.len == 0: return
  let n = c.tls.pushRecords(c.pending)
  if n > 0: c.pending = c.pending[n .. ^1]

proc tlsWrite(c: var Conn; data: string) =
  ## Runs the handshake (its first call), then sends `data`. Raises IOError with the reason when the
  ## server is not trusted or the handshake fails.
  var off = 0
  while true:
    try:
      c.tls.checkPeer()
    except TlsError as e:
      c.sendRecords()                # the alert, if the engine has one
      raise newException(IOError, e.msg)
    c.sendRecords()
    if c.tls.handshakeDone:
      if off < data.len:
        off += c.tls.pushApp(data.toOpenArrayByte(off, data.high))
      c.tls.flush()
      c.sendRecords()
      if off >= data.len: return
      continue
    if c.tls.isClosed: raise c.failed
    let before = c.pending.len
    c.feed()
    if c.pending.len == before and not c.tlsReceive():
      raise newException(IOError, "the server closed the connection in the TLS handshake")

proc tlsRead(c: var Conn): bool =
  ## Appends plaintext to `buf`. False only when the server closed the session cleanly
  ## (close_notify); a TLS stream that just stops is an error.
  while true:
    var app: seq[byte]
    try:
      c.tls.pullApp(app)
    except TlsError as e:
      raise newException(IOError, e.msg)
    if app.len > 0:
      let old = c.buf.len
      c.buf.setLen(old + app.len)
      copyMem(c.buf[old].addr, app[0].addr, app.len)
      return true
    c.sendRecords()                  # what the engine has to say (a TLS 1.3 key update, an alert)
    if c.tls.isClosed:
      if c.tls.errorMessage == cleanClose: return false
      raise c.failed
    let before = c.pending.len
    c.feed()
    if c.pending.len == before and not c.tlsReceive():
      raise newException(IOError,
        "the server closed the connection without a TLS close (the answer was cut short)")

# ---------------------------------------------------------------- HTTP/1.1

proc writeAll(c: var Conn; data: string) =
  if c.tls != nil: c.tlsWrite(data)
  elif data.len > 0: c.sockSend(data.toOpenArrayByte(0, data.high))

proc fill(c: var Conn): bool =
  ## More bytes into `buf`. False at the end of the stream.
  if c.eof: return false
  if c.pos > 0:
    c.buf = c.buf[c.pos .. ^1]
    c.pos = 0
  if c.tls != nil:
    if c.tlsRead(): return true
  else:
    var chunk: array[16384, byte]
    let n = c.sockRecv(chunk)
    if n > 0:
      let old = c.buf.len
      c.buf.setLen(old + n)
      copyMem(c.buf[old].addr, chunk[0].addr, n)
      return true
  c.eof = true
  false

proc cutShort(what: string): ref IOError =
  newException(IOError, "the answer was cut short (" & what & ")")

proc readLine(c: var Conn): string =
  while true:
    let i = c.buf.find("\r\n", c.pos)
    if i >= 0:
      result = c.buf[c.pos ..< i]
      c.pos = i + 2
      return
    if c.buf.len - c.pos > maxHeaderBytes:
      raise newException(IOError, "a line of the answer is longer than " & $maxHeaderBytes & " bytes")
    if not c.fill(): raise cutShort("in the header")

proc readExactly(c: var Conn; n: int; into: var string) =
  while c.buf.len - c.pos < n:
    if not c.fill(): raise cutShort("the body is shorter than its length")
  into.add c.buf[c.pos ..< c.pos + n]
  c.pos += n

proc readToEnd(c: var Conn; into: var string) =
  while c.fill(): discard
  into.add c.buf[c.pos .. ^1]
  c.pos = c.buf.len

proc readChunked(c: var Conn; into: var string) =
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

proc readResponse(c: var Conn): HttpResult =
  while true:
    let status = c.readLine()
    # "HTTP/1.1 200 OK"; the reason may be missing
    let parts = status.split(' ', 2)
    if parts.len < 2 or not parts[0].startsWith("HTTP/1.") or parts[1].len != 3:
      raise cutShort("status line " & status.substr(0, 40).escape)
    try:
      result.code = parseInt(parts[1])
    except ValueError:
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

proc connect(host: string; port: int; timeoutMs: int): Socket =
  ## Every address family in turn (IPv6 literals and names that resolve only to IPv6 too).
  var lastErr = ""
  for domain in (if ':' in host: @[AF_INET6] else: @[AF_INET, AF_INET6]):
    let s = newSocket(domain, SOCK_STREAM, IPPROTO_TCP, buffered = false)
    try:
      s.connect(host, Port(port), timeoutMs)
      return s
    except CatchableError as e:
      lastErr = e.msg
      s.close()
  raise newException(IOError, "cannot connect to " & host & ":" & $port & ": " & lastErr)

proc doRequest(tls: TlsConfig; meth: HttpMethod; url, body: string; headers: seq[(string, string)];
    timeoutMs: int): HttpResult =
  let u = parseUri(url)
  let https = case u.scheme.toLowerAscii
    of "https": true
    of "http": false
    else: raise newException(IOError, "not an http or https URL: " & url)
  let host = u.hostname
  let port = if u.port.len > 0: parseInt(u.port) elif https: 443 else: 80
  var target = if u.path.len > 0: u.path else: "/"
  if u.query.len > 0: target.add "?" & u.query
  var c = Conn(timeoutMs: timeoutMs)
  c.sock = connect(host, port, timeoutMs)
  defer: c.sock.close()
  c.fd = c.sock.getFd
  if https:
    if tls == nil: raise newException(IOError, "no TLS context for " & url)
    # The name or IP address of the URL is checked against the certificate. No ALPN: the
    # session speaks HTTP/1.1 whatever the server prefers.
    try: c.tls = newClientTls(tls, host, [])
    except TlsError as e: raise newException(IOError, e.msg)
  let hostHeader = (if ':' in host: "[" & host & "]" else: host) & (if u.port.len > 0: ":" & u.port else: "")
  var req = $meth & " " & target & " HTTP/1.1\r\nHost: " & hostHeader & "\r\nConnection: close\r\n"
  for (k, v) in headers:
    req.add k & ": " & v & "\r\n"
  if body.len > 0 or meth in {HttpPost, HttpPut, HttpPatch}:
    req.add "Content-Length: " & $body.len & "\r\n"
  req.add "\r\n"
  req.add body
  c.writeAll(req)
  result = c.readResponse()
  if c.tls != nil and not c.tls.isClosed:
    # close_notify: the answer is whole, and a server that keeps TLS 1.2 sessions by id keeps a
    # session only of a connection that was closed properly. Best effort: the answer is ours.
    try:
      c.tls.close()
      c.sendRecords()
    except CatchableError: discard

proc newTypedTransport*(cfg: ClusterConfig): TypedTransport =
  ## The token file is read again for every request: a bound token is rotated.
  ##
  ## Every request has a connection of its own (`Connection: close`): nothing is kept between
  ## requests that a server's idle time or request limit could close under us. A failed request
  ## is sent once more. The TLS configuration keeps the last session, so the next connection to
  ## the same server can resume it (for ten minutes) and skip the public-key work of a handshake:
  ## with TLS 1.3 (tickets), and with TLS 1.2 when the server keeps sessions by id.
  ##
  ## For an `https` server the trust anchors are read once, here, from `caPem`, `caFile` (or the system's
  ## bundle), and the client certificate and key, if any (mutual TLS), from the `clientCert*` and
  ## `clientKey*` fields; they go when the transport (the client that holds it) is dropped. Raises KubeError
  ## when they cannot be read. An `http` server needs none.
  let timeout = if cfg.timeoutMs > 0: cfg.timeoutMs else: 30000
  var tls: TlsContext
  if not cfg.apiBase.toLowerAscii.startsWith("https:") and
      (cfg.clientCertPem.len + cfg.clientCertFile.len + cfg.clientKeyPem.len + cfg.clientKeyFile.len > 0):
    raise newException(KubeError, "a client certificate is for an https server; apiBase is " & cfg.apiBase)
  if cfg.apiBase.toLowerAscii.startsWith("https:"):
    tls = newTlsContext(cfg)
  result = proc(meth: HttpMethod; url, body, contentType: string): HttpResult {.gcsafe.} =
    {.cast(gcsafe).}:
      # JSON for the objects; the log of a Pod is text/plain. k3s 1.31 answers
      # the log with 200 to a request that accepts only JSON as well (checked
      # by hand), but a server need not.
      var h = @{"Accept": "application/json, text/plain;q=0.9, */*;q=0.8"}
      if body.len > 0:
        h.add ("Content-Type", if contentType.len > 0: contentType else: "application/json")
      if cfg.tokenFile.len > 0:
        h.add ("Authorization", "Bearer " & readFile(cfg.tokenFile).strip())
      elif cfg.token.len > 0:
        h.add ("Authorization", "Bearer " & cfg.token)
      for attempt in 1 .. 2:
        try:
          return doRequest(tls.conf, meth, url, body, h, timeout)
        except CatchableError:
          if attempt == 2:
            raise

proc newTransport*(cfg: ClusterConfig): Transport =
  ## `newTypedTransport` with `application/json` for every body (what a `Transport` can say).
  let typed = newTypedTransport(cfg)
  result = proc(meth: HttpMethod; url, body: string): HttpResult {.gcsafe.} =
    typed(meth, url, body, "")
