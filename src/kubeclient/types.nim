## Types shared by the modules.

import std/httpclient

type
  HttpResult* = object
    code*: int
    body*: string

  ## The only thing the client needs from the network. The tests put a fake
  ## in its place.
  Transport* = proc(meth: HttpMethod; url, body: string): HttpResult {.gcsafe.}

  KubeError* = object of CatchableError
