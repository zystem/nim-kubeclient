## Types shared by the modules.

import std/httpcore

type
  HttpResult* = object
    code*: int
    body*: string

  ## The only thing the client needs from the network. The tests put a fake
  ## in its place.
  Transport* = proc(meth: HttpMethod; url, body: string): HttpResult {.gcsafe.}

  ## The same, with the Content-Type of the body: a patch is not `application/json`. "" means
  ## `application/json`.
  TypedTransport* = proc(meth: HttpMethod; url, body, contentType: string): HttpResult {.gcsafe.}

  KubeError* = object of CatchableError
