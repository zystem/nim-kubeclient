## Where the API server is and how to talk to it.

import std/[os, strutils, uri]
import ./types

const
  ServiceAccountDir* = "/var/run/secrets/kubernetes.io/serviceaccount"

type
  ClusterConfig* = object
    apiBase*: string      ## "https://10.0.0.1:443", no trailing slash
    tokenFile*: string    ## read again for every request; "" sends no token (unless `token` is set)
    token*: string        ## a token as text, used when `tokenFile` is ""; "" sends none
    caFile*: string       ## "" uses the system roots (unless `caPem` is set)
    caPem*: string        ## the CA certificate(s) as PEM text, instead of `caFile`; both set is a KubeError
    clientCertFile*: string  ## the client certificate (chain, leaf first) for mutual TLS; PEM file
    clientKeyFile*: string   ## its private key: RSA or ECDSA, unencrypted PEM (Ed25519 is not supported)
    clientCertPem*: string   ## the same as PEM text, instead of the file
    clientKeyPem*: string
    timeoutMs*: int       ## 0 means 30000

proc inClusterConfig*(saDir = ServiceAccountDir): ClusterConfig =
  ## The ServiceAccount of the Pod. Raises KubeError outside a cluster.
  let host = getEnv("KUBERNETES_SERVICE_HOST")
  let port = getEnv("KUBERNETES_SERVICE_PORT", "443")
  if host.len == 0:
    raise newException(KubeError, "KUBERNETES_SERVICE_HOST is not set: not in a cluster")
  for f in ["token", "ca.crt"]:
    if not fileExists(saDir / f):
      raise newException(KubeError, "missing " & saDir / f)
  let h = if ':' in host: "[" & host & "]" else: host   # IPv6
  ClusterConfig(apiBase: "https://" & h & ":" & port,
    tokenFile: saDir / "token", caFile: saDir / "ca.crt")

proc devConfig*(apiBase: string; tokenFile = ""): ClusterConfig =
  ## For `kubectl proxy` or a fake server: plain HTTP is allowed here.
  ClusterConfig(apiBase: apiBase.strip(chars = {'/'}), tokenFile: tokenFile)

proc ownNamespace*(saDir = ServiceAccountDir): string =
  ## The namespace of this Pod; "" outside a cluster.
  let f = saDir / "namespace"
  if fileExists(f): readFile(f).strip() else: ""

proc cleartextTokenWarning*(cfg: ClusterConfig): string =
  ## "" or a warning: the config sends a token to an `http` server that is not on this machine, so
  ## the token crosses the network in clear text. `newClient` writes it to stderr. A loopback
  ## server (`kubectl proxy`, a test) is the intended use of `http` and gets no warning.
  let u = parseUri(cfg.apiBase)
  if u.scheme.toLowerAscii != "http": return ""
  if cfg.tokenFile.len == 0 and cfg.token.len == 0: return ""
  let host = u.hostname.toLowerAscii
  if host == "localhost" or host == "::1" or host == "127.0.0.1" or host.startsWith("127."): return ""
  "kubeclient: warning: " & cfg.apiBase & " is an http URL and the config has a token: the token is sent in clear text; use https"
