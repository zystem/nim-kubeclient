## HTTP transport to the API server.

import std/[httpclient, net, strutils]
import ./[types, config]

proc doRequest(client: HttpClient; meth: HttpMethod; url, body: string;
    headers: HttpHeaders): HttpResult =
  let resp = client.request(url, httpMethod = meth, body = body, headers = headers)
  HttpResult(code: resp.code.int, body: resp.body)

proc newTransport*(cfg: ClusterConfig): Transport =
  ## The token file is read again for every request: a bound token is rotated.
  ##
  ## Every request has a connection of its own. A connection that is kept
  ## runs into the server's idle time or request limit, and then Nim 2.2's
  ## `std/net` `send` loops for ever when it writes the body of a request to
  ## the closed socket (fixed in Nim 2.4). A failed request is sent once more.
  let timeout = if cfg.timeoutMs > 0: cfg.timeoutMs else: 30000
  let ctx =
    if cfg.caFile.len > 0:
      newContext(verifyMode = CVerifyPeer, caFile = cfg.caFile)
    else:
      newContext(verifyMode = CVerifyPeer)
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
        let client = newHttpClient(sslContext = ctx, timeout = timeout)
        try:
          return doRequest(client, meth, url, body, h)
        except CatchableError:
          if attempt == 2:
            raise
        finally:
          client.close()
