## HTTP transport to the API server.

import std/[atomics, httpclient, net, strutils]
import ./[types, config]

type
  TlsContext = object
    ## The TLS context of one transport. `std/net` gives a `ref` that nothing frees (17 KB and more stay in OpenSSL until `destroyContext`), so the transport holds it in
    ## an object that destroys it: when the client, and with it the closure of the transport, is dropped, the context goes too.
    ctx: SslContext

var contextsInUse: Atomic[int]

proc `=destroy`(t: TlsContext) =
  if t.ctx != nil:
    try:
      t.ctx.destroyContext()
    except Exception:
      discard                 # nothing is left to do with a context that fails to go
    discard contextsInUse.fetchSub(1)
  `=destroy`(t.ctx)

proc `=copy`(dest: var TlsContext; src: TlsContext) {.error.}
proc `=dup`(src: TlsContext): TlsContext {.error.}

proc tlsContextsInUse*(): int =
  ## How many contexts that transports made are still alive. For a test that drops a client and wants to know that its context went with it.
  contextsInUse.load

proc newTlsContext(caFile: string): TlsContext =
  let ctx =
    if caFile.len > 0:
      newContext(verifyMode = CVerifyPeer, caFile = caFile)
    else:
      newContext(verifyMode = CVerifyPeer)
  discard contextsInUse.fetchAdd(1)
  TlsContext(ctx: ctx)

proc doRequest(client: HttpClient; meth: HttpMethod; url, body: string;
    headers: HttpHeaders): HttpResult =
  try:
    let resp = client.request(url, httpMethod = meth, body = body, headers = headers)
    HttpResult(code: resp.code.int, body: resp.body)
  except IndexDefect as e:
    # `std/httpclient` splits the status line and indexes the parts: an answer
    # cut short (a server or a proxy that drops the connection in the middle of
    # the line) is a Defect, which nothing below this procedure catches. It is
    # a failed request like any other, and is sent once more.
    raise newException(IOError, "the answer was cut short (" & e.msg & ")")

proc newTransport*(cfg: ClusterConfig): Transport =
  ## The token file is read again for every request: a bound token is rotated.
  ##
  ## Every request has a connection of its own. A connection that is kept
  ## runs into the server's idle time or request limit, and then Nim 2.2's
  ## `std/net` `send` loops for ever when it writes the body of a request to
  ## the closed socket (fixed in Nim 2.4). A failed request is sent once more.
  ##
  ## The TLS context is made once, and goes when the transport (the client that
  ## holds it) is dropped.
  let timeout = if cfg.timeoutMs > 0: cfg.timeoutMs else: 30000
  var tls = newTlsContext(cfg.caFile)     # declared before the clients that use it
  result = proc(meth: HttpMethod; url, body: string): HttpResult {.gcsafe.} =
    {.cast(gcsafe).}:
      var h = newHttpHeaders()
      # JSON for the objects; the log of a Pod is text/plain. k3s 1.31 answers
      # the log with 200 to a request that accepts only JSON as well (checked
      # by hand), but a server need not.
      h["Accept"] = "application/json, text/plain;q=0.9, */*;q=0.8"
      if body.len > 0:
        h["Content-Type"] = "application/json"
      if cfg.tokenFile.len > 0:
        h["Authorization"] = "Bearer " & readFile(cfg.tokenFile).strip()
      for attempt in 1 .. 2:
        let client = newHttpClient(sslContext = tls.ctx, timeout = timeout)
        try:
          return doRequest(client, meth, url, body, h)
        except CatchableError:
          if attempt == 2:
            raise
        finally:
          client.close()
