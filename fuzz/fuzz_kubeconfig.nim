## Fuzz target: `kubeconfigFromText`, the whole path from the bytes of a kubeconfig to a
## ClusterConfig. The only exception allowed is KubeError. What it gave must hold the rules it
## documents: an `apiBase` that is not empty, no CA both as text and as a file, and so on for
## the client certificate and key; and the same text read again gives the same answer.
import std/strutils
include harness
import ../src/kubeclient/[types, config, kubeconfig]

proc same(a, b: ClusterConfig): bool =
  a.apiBase == b.apiBase and a.tokenFile == b.tokenFile and a.token == b.token and
    a.caFile == b.caFile and a.caPem == b.caPem and a.clientCertFile == b.clientCertFile and
    a.clientKeyFile == b.clientKeyFile and a.clientCertPem == b.clientCertPem and
    a.clientKeyPem == b.clientKeyPem

proc fuzzOne(data: string) =
  var cfg: ClusterConfig
  try: cfg = kubeconfigFromText(data, "/fuzz/config", "")
  except KubeError as e:
    if "/fuzz/config" notin e.msg: fault("an error that does not name the file: " & e.msg)
    return
  if cfg.apiBase.len == 0: fault("no server")
  if cfg.apiBase.endsWith("/"): fault("the server ends with a slash")
  if cfg.caPem.len > 0 and cfg.caFile.len > 0: fault("a CA as text and as a file")
  if cfg.clientCertPem.len > 0 and cfg.clientCertFile.len > 0: fault("a client certificate as text and as a file")
  if cfg.clientKeyPem.len > 0 and cfg.clientKeyFile.len > 0: fault("a client key as text and as a file")
  for pem in [cfg.caPem, cfg.clientCertPem, cfg.clientKeyPem]:
    if pem.len > 0 and "-----BEGIN" notin pem: fault("a PEM text without BEGIN")
  for f in [cfg.caFile, cfg.clientCertFile, cfg.clientKeyFile, cfg.tokenFile]:
    if f.len > 0 and not f.startsWith("/"): fault("a relative path: " & f)
  var again: ClusterConfig
  try: again = kubeconfigFromText(data, "/fuzz/config", "")
  except KubeError: fault("the same text was read once and refused once")
  if not same(cfg, again): fault("the same text gave two answers")
