## `kubeconfigConfig`: the cluster, the context and the credentials of a kubeconfig file.
##
## It reads only what a client of this package can use, and refuses the rest with a KubeError
## that says why: a file that asks for something it cannot do is never read as one that asks for
## less (no silent fallback to no authentication, no skipping of the TLS check).
import std/[base64, os, strutils]
import ./[types, config, kubeyaml]

const
  clusterKeys = ["server", "certificate-authority", "certificate-authority-data", "extensions", "disable-compression"]
  userKeys = ["client-certificate", "client-certificate-data", "client-key", "client-key-data", "token", "tokenFile", "extensions"]
  contextKeys = ["cluster", "user", "namespace", "extensions"]

proc reason(key: string): string =
  case key
  of "exec": "a credential plugin (exec) is not supported: it runs a program"
  of "auth-provider": "an auth-provider is not supported"
  of "username", "password": "a user name and password are not supported"
  of "as", "as-uid", "as-groups", "as-user-extra": "impersonation is not supported"
  of "insecure-skip-tls-verify": "skipping the check of the server's certificate is not supported; give its CA"
  of "proxy-url": "a proxy is not supported"
  of "tls-server-name": "tls-server-name is not supported"
  else: "this key is not supported"

proc inFile(path, msg: string): ref KubeError =
  newException(KubeError, "kubeconfig " & path & ": " & msg)

proc scalarOf(path: string; n: Node; what: string): string =
  if n == nil: return ""
  if n.kind != nkScalar: raise inFile(path, "line " & $n.line & ": " & what & " must be a text")
  n.text

proc checkKeys(path: string; n: Node; allowed: openArray[string]; what: string) =
  if n == nil: return
  if n.kind != nkMap: raise inFile(path, "line " & $n.line & ": " & what & " must be a mapping")
  for (k, v) in n.pairs:
    if k notin allowed:
      # insecure-skip-tls-verify: false asks for nothing that is not done
      if k == "insecure-skip-tls-verify" and v.kind == nkScalar and v.text == "false": continue
      raise inFile(path, "line " & $v.line & ": " & what & " has `" & k & "`: " & reason(k))

proc named(path: string; list: Node; name, what: string): Node =
  ## The entry of a list of `{name: ..., <what>: ...}` with this exact name; nil when none.
  if list == nil: return nil
  if list.kind != nkSeq: raise inFile(path, "line " & $list.line & ": " & what & "s must be a list")
  for item in list.items:
    if item.kind == nkMap and scalarOf(path, item.get("name"), "name") == name:
      return item

proc names(list: Node): string =
  var all: seq[string]
  if list != nil and list.kind == nkSeq:
    for item in list.items:
      if item.kind == nkMap and item.get("name") != nil and item.get("name").kind == nkScalar:
        all.add item.get("name").text
  if all.len == 0: "none" else: all.join(", ")

proc pemOf(path, field: string; data: string): string =
  ## `data` is base64 of a PEM text.
  try: result = base64.decode(data)
  except ValueError: raise inFile(path, field & " is not valid base64")
  if "-----BEGIN" notin result:
    raise inFile(path, field & " is not a PEM text once decoded")

proc fileOf(dir, f: string): string =
  if f.isAbsolute: f else: dir / f

proc kubeconfigPath(path: string): string =
  if path.len > 0: return path
  let env = getEnv("KUBECONFIG")
  if env.len > 0:
    if PathSep in env:
      raise newException(KubeError, "KUBECONFIG names several files; merging them is not supported: give one path")
    return env
  getHomeDir() / ".kube" / "config"

proc kubeconfigFromText*(src, file: string; context = ""): ClusterConfig =
  ## The same as `kubeconfigConfig`, for the text of a kubeconfig that is already read: `file` is
  ## only the name in the messages and the directory that a relative path in the text is taken from.
  ## Raises KubeError. (The fuzz target calls it with any bytes.)
  let root = try: parseYamlSubset(src)
             except YamlError as e: raise inFile(file, e.msg)
  let dir = absolutePath(file).parentDir
  let ctxName = if context.len > 0: context else: scalarOf(file, root.get("current-context"), "current-context")
  if ctxName.len == 0:
    raise inFile(file, "no context is given and the file has no current-context")
  let ctxEntry = named(file, root.get("contexts"), ctxName, "context")
  if ctxEntry == nil:
    raise inFile(file, "the context " & ctxName.escape & " is not in the file (it has: " & names(root.get("contexts")) & ")")
  let ctx = ctxEntry.get("context")
  checkKeys(file, ctx, contextKeys, "the context " & ctxName.escape)
  let clusterName = scalarOf(file, ctx.get("cluster"), "cluster")
  let userName = scalarOf(file, ctx.get("user"), "user")
  let clusterEntry = named(file, root.get("clusters"), clusterName, "cluster")
  if clusterEntry == nil:
    raise inFile(file, "the cluster " & clusterName.escape & " of the context " & ctxName.escape &
      " is not in the file (it has: " & names(root.get("clusters")) & ")")
  let cluster = clusterEntry.get("cluster")
  checkKeys(file, cluster, clusterKeys, "the cluster " & clusterName.escape)
  let server = scalarOf(file, cluster.get("server"), "server").strip(chars = {'/'}, leading = false)
  if server.len == 0: raise inFile(file, "the cluster " & clusterName.escape & " has no server")
  result.apiBase = server
  let caData = scalarOf(file, cluster.get("certificate-authority-data"), "certificate-authority-data")
  let caPath = scalarOf(file, cluster.get("certificate-authority"), "certificate-authority")
  if caData.len > 0 and caPath.len > 0:
    raise inFile(file, "the cluster " & clusterName.escape & " has certificate-authority and certificate-authority-data: give one")
  if caData.len > 0: result.caPem = pemOf(file, "certificate-authority-data", caData)
  elif caPath.len > 0: result.caFile = fileOf(dir, caPath)
  if userName.len > 0:
    let userEntry = named(file, root.get("users"), userName, "user")
    if userEntry == nil:
      raise inFile(file, "the user " & userName.escape & " of the context " & ctxName.escape &
        " is not in the file (it has: " & names(root.get("users")) & ")")
    let user = userEntry.get("user")
    checkKeys(file, user, userKeys, "the user " & userName.escape)
    let certData = scalarOf(file, user.get("client-certificate-data"), "client-certificate-data")
    let certPath = scalarOf(file, user.get("client-certificate"), "client-certificate")
    let keyData = scalarOf(file, user.get("client-key-data"), "client-key-data")
    let keyPath = scalarOf(file, user.get("client-key"), "client-key")
    if certData.len > 0 and certPath.len > 0:
      raise inFile(file, "the user " & userName.escape & " has client-certificate and client-certificate-data: give one")
    if keyData.len > 0 and keyPath.len > 0:
      raise inFile(file, "the user " & userName.escape & " has client-key and client-key-data: give one")
    if certData.len > 0: result.clientCertPem = pemOf(file, "client-certificate-data", certData)
    elif certPath.len > 0: result.clientCertFile = fileOf(dir, certPath)
    if keyData.len > 0: result.clientKeyPem = pemOf(file, "client-key-data", keyData)
    elif keyPath.len > 0: result.clientKeyFile = fileOf(dir, keyPath)
    result.token = scalarOf(file, user.get("token"), "token")
    let tokenPath = scalarOf(file, user.get("tokenFile"), "tokenFile")
    if tokenPath.len > 0: result.tokenFile = fileOf(dir, tokenPath)

proc kubeconfigConfig*(path = ""; context = ""): ClusterConfig =
  ## The cluster of a kubeconfig file. `path` "" is the file in `KUBECONFIG` (one file; several
  ## are refused), else `~/.kube/config`. `context` "" is the `current-context` of the file;
  ## a name is matched exactly (`admin@home` is a name). Raises KubeError.
  ##
  ## Read: `server`, `certificate-authority(-data)`, `client-certificate(-data)`,
  ## `client-key(-data)`, `token`, `tokenFile`. A path in the file that is not absolute is taken
  ## from the directory of the file. The data fields are base64 of a PEM text. Refused, with the
  ## reason: `exec`, `auth-provider`, `username`/`password`, impersonation (`as`...),
  ## `insecure-skip-tls-verify: true`, `proxy-url`, `tls-server-name`, any key not listed, and a
  ## field given both as data and as a file. The client key must be RSA or ECDSA (Ed25519 is
  ## not supported by BearSSL; `newClient` says so).
  let file = kubeconfigPath(path)
  let src = try: readFile(file)
            except IOError as e: raise newException(KubeError, "cannot read the kubeconfig " & file & ": " & e.msg)
  kubeconfigFromText(src, file, context)
