## HTTP transport to the API server.

import std/[httpclient, net, strutils]
import ./[types, config]

proc doRequest(client: HttpClient; meth: HttpMethod; url, body: string;
    headers: HttpHeaders): HttpResult =
  let resp = client.request(url, httpMethod = meth, body = body, headers = headers)
  HttpResult(code: resp.code.int, body: resp.body)

proc newTransport*(cfg: ClusterConfig): Transport =
  ## The token file is read again for every request: a bound token is rotated.
  ## If a request fails (the server closed an idle connection), the client
  ## connects again and sends it once more.
  let timeout = if cfg.timeoutMs > 0: cfg.timeoutMs else: 30000
  let ctx =
    if cfg.caFile.len > 0:
      newContext(verifyMode = CVerifyPeer, caFile = cfg.caFile)
    else:
      newContext(verifyMode = CVerifyPeer)
  var client = newHttpClient(sslContext = ctx, timeout = timeout)
  result = proc(meth: HttpMethod; url, body: string): HttpResult {.gcsafe.} =
    {.cast(gcsafe).}:
      var h = newHttpHeaders()
      h["Accept"] = "application/json"
      if body.len > 0:
        h["Content-Type"] = "application/json"
      if cfg.tokenFile.len > 0:
        h["Authorization"] = "Bearer " & readFile(cfg.tokenFile).strip()
      try:
        return doRequest(client, meth, url, body, h)
      except CatchableError:
        client.close()
        client = newHttpClient(sslContext = ctx, timeout = timeout)
        return doRequest(client, meth, url, body, h)
