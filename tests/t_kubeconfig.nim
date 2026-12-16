## The strict YAML reader (kubeclient/kubeyaml) and `kubeconfigConfig`: what is read, and what is refused.
import std/[base64, os, strutils]
import unittest2
import kubeclient
import kubeclient/kubeyaml

const pem = "-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n"
let dir = getTempDir() / "kubeclient-t-kubeconfig"
let b64 = encode(pem)

proc scalar(n: Node): string =
  doAssert n != nil and n.kind == nkScalar
  n.text

proc kubeconfig(extraCluster = ""; extraUser = ""; extraContext = ""; user = "admin"): string =
  ## What `kubectl config view --raw` writes (the list at the indent of its key), with extra lines
  ## (each with its own indent) in the cluster, the user and the context.
  "apiVersion: v1\n" &
  "clusters:\n" &
  "- cluster:\n" &
  "    certificate-authority-data: " & b64 & "\n" &
  "    server: https://10.0.0.1:6443/\n" & extraCluster &
  "  name: home\n" &
  "contexts:\n" &
  "- context:\n" &
  "    cluster: home\n" &
  "    user: " & user & "\n" & extraContext &
  "  name: admin@home\n" &
  "current-context: admin@home\n" &
  "kind: Config\n" &
  "preferences: {}\n" &
  "users:\n" &
  "- name: admin\n" &
  "  user:\n" &
  "    client-certificate-data: " & b64 & "\n" &
  "    client-key-data: " & encode("-----BEGIN EC PRIVATE KEY-----\nBBBB\n-----END EC PRIVATE KEY-----\n") & "\n" & extraUser

proc load(text: string; context = ""): ClusterConfig =
  createDir dir
  writeFile(dir / "config", text)
  kubeconfigConfig(dir / "config", context)

proc refused(text: string; words: varargs[string]): string =
  ## The message of the KubeError, which must hold every word.
  try:
    discard load(text)
  except KubeError as e:
    for w in words:
      check w in e.msg
    return e.msg
  fail()

suite "the YAML reader":
  test "block mappings and lists, a list at the indent of its key, comments, quotes":
    let n = parseYamlSubset("""
# a comment
a: 1   # another
b:
- x
- "y # not a comment"
- 'it''s'
c:
  d: "q\"uote"
  e:
    - f: 1
      g: 2
    - f: 3
empty:
list: []
map: {}
""")
    check n.get("a").scalar == "1"
    check n.get("b").items.len == 3
    check n.get("b").items[1].scalar == "y # not a comment"
    check n.get("b").items[2].scalar == "it's"
    check n.get("c").get("d").scalar == "q\"uote"
    let e = n.get("c").get("e")
    check e.items.len == 2
    check e.items[0].get("g").scalar == "2"
    check e.items[1].get("f").scalar == "3"
    check n.get("empty").scalar == ""
    check n.get("list").kind == nkSeq and n.get("list").items.len == 0
    check n.get("map").kind == nkMap and n.get("map").pairs.len == 0

  test "a plain value may hold a colon without a space, a quote inside, base64":
    let n = parseYamlSubset("server: https://h:6443/x\nname: o'brien\nd: QUJD+/==\n")
    check n.get("server").scalar == "https://h:6443/x"
    check n.get("name").scalar == "o'brien"
    check n.get("d").scalar == "QUJD+/=="

  test "a first --- and a byte order mark are accepted, an empty text is an empty mapping":
    check parseYamlSubset("---\na: 1\n").get("a").scalar == "1"
    check parseYamlSubset("\xEF\xBB\xBFa: 1\n").get("a").scalar == "1"
    check parseYamlSubset("# only a comment\n\n").kind == nkMap

  test "what is refused, with the line":
    proc bad(src, what: string) =
      try:
        discard parseYamlSubset(src)
        checkpoint "accepted: " & src
        fail()
      except YamlError as e:
        check what in e.msg
        check e.msg.startsWith("line ")
    bad("a: [1, 2]\n", "flow style")
    bad("a: {b: 1}\n", "flow style")
    bad("a: &x 1\n", "anchors")
    bad("a: *x\n", "anchors")
    bad("a: !!str 1\n", "tags")
    bad("a: |\n  text\n", "block scalar")
    bad("a: >\n  text\n", "block scalar")
    bad("a: one\n  two\n", "indentation")
    bad("a: 1\na: 2\n", "repeated")
    bad("a: 1\n---\nb: 2\n", "more than one document")
    bad("a: 1\n...\n", "document markers")
    bad("a:\n\tb: 1\n", "tab")
    bad("a: 'open\n", "not closed")
    bad("a: \"x\" y\n", "after the closing quote")
    bad("a: \"\\u0041\"\n", "escape")
    bad("a: b: c\n", "colon")
    bad("just text\n", "key: value")
    bad("a: 1\n- b\n", "list item")
    bad("a: - b\n", "list item")
    bad("? a\n: b\n", "complex key")
    bad("a:\n   b: 1\n  c: 2\n", "indentation")
    bad("a: 1\n  b: 2\n", "indentation")
    check true
    try:
      discard parseYamlSubset("a: 1\nb: [1\n")
    except YamlError as e:
      check e.msg.startsWith("line 2:")

suite "the YAML reader: nesting (found by the fuzz target, 2026-12-16)":
  proc nested(levels: int; item: string): string =
    for i in 0 ..< levels:
      result.add repeat(' ', i) & item & "\n"

  test "20000 nested lists are an error, not a stack overflow":
    # one line, "- - - ... x": every dash is a list inside the list before it
    for text in [repeat("- ", 20000) & "x", nested(3000, "a:") & repeat(' ', 3000) & "a: x"]:
      let e = try: (discard parseYamlSubset(text); "")
              except YamlError as e: e.msg
      check "levels deep" in e and e.startsWith("line ")

  test "the limit is MaxDepth: that many levels are read, one more is refused":
    for item in ["a:", "-"]:
      # the last line holds a scalar after the last indicator, so the number of blocks is `levels`
      let ok = nested(MaxDepth - 1, item) & repeat(' ', MaxDepth - 1) & (if item == "-": "- x" else: "a: x") & "\n"
      discard parseYamlSubset(ok)
      let tooDeep = nested(MaxDepth, item) & repeat(' ', MaxDepth) & (if item == "-": "- x" else: "a: x") & "\n"
      expect YamlError: discard parseYamlSubset(tooDeep)

suite "kubeconfigConfig":
  setup:
    removeDir dir
    createDir dir
  teardown:
    delEnv("KUBECONFIG")
    removeDir dir

  test "what kubectl writes: the server (no trailing slash), the CA, the client certificate and key as text":
    let cfg = load(kubeconfig())
    check cfg.apiBase == "https://10.0.0.1:6443"
    check cfg.caPem == pem
    check cfg.clientCertPem == pem
    check cfg.clientKeyPem.startsWith("-----BEGIN EC PRIVATE KEY-----")
    check cfg.caFile == "" and cfg.clientCertFile == "" and cfg.token == "" and cfg.tokenFile == ""

  test "a context is found by its exact name, with an @ in it; a missing one lists the others":
    check load(kubeconfig(), "admin@home").apiBase == "https://10.0.0.1:6443"
    try:
      discard load(kubeconfig(), "admin")
      fail()
    except KubeError as e:
      check "the context \"admin\" is not in the file" in e.msg
      check "admin@home" in e.msg

  test "paths are taken from the directory of the file; a token and a tokenFile":
    let text = kubeconfig(extraUser = "    tokenFile: tok\n    token: inline\n")
                 .replace("    certificate-authority-data: " & b64 & "\n", "    certificate-authority: ca.pem\n")
                 .replace("    client-certificate-data: " & b64 & "\n", "    client-certificate: /abs/c.pem\n")
                 .replace("    client-key-data: " & encode("-----BEGIN EC PRIVATE KEY-----\nBBBB\n-----END EC PRIVATE KEY-----\n") & "\n", "    client-key: k.pem\n")
    let cfg = load(text)
    check cfg.caFile == dir / "ca.pem"
    check cfg.clientCertFile == "/abs/c.pem"
    check cfg.clientKeyFile == dir / "k.pem"
    check cfg.tokenFile == dir / "tok"
    check cfg.token == "inline"

  test "a user with only a token, a context without a user":
    let onlyToken = "clusters:\n- cluster:\n    server: https://h\n  name: c\ncontexts:\n- context:\n    cluster: c\n    user: u\n  name: x\n" &
                    "users:\n- name: u\n  user:\n    token: abc\n"
    check load(onlyToken, "x").token == "abc"
    let noUser = "clusters:\n- cluster:\n    server: https://h\n  name: c\ncontexts:\n- context:\n    cluster: c\n  name: x\n"
    check load(noUser, "x").token == ""

  test "path from KUBECONFIG; several files are refused; a missing file is a KubeError":
    createDir dir
    writeFile(dir / "config", kubeconfig())
    putEnv("KUBECONFIG", dir / "config")
    check kubeconfigConfig().apiBase == "https://10.0.0.1:6443"
    putEnv("KUBECONFIG", dir / "config" & PathSep & dir / "other")
    expect KubeError: discard kubeconfigConfig()
    putEnv("KUBECONFIG", dir / "nothing")
    try:
      discard kubeconfigConfig()
      fail()
    except KubeError as e:
      check "cannot read the kubeconfig" in e.msg

  test "refused: exec, auth-provider, a name and password, impersonation":
    discard refused(kubeconfig(extraUser = "    exec:\n      command: aws\n"), "exec", "not supported", "line ")
    discard refused(kubeconfig(extraUser = "    auth-provider:\n      name: gcp\n"), "auth-provider", "not supported")
    discard refused(kubeconfig(extraUser = "    username: u\n    password: p\n"), "not supported")
    discard refused(kubeconfig(extraUser = "    as: root\n"), "impersonation")
    discard refused(kubeconfig(extraUser = "    something-new: 1\n"), "something-new", "not supported")

  test "refused: skipping the TLS check, a proxy, tls-server-name, other keys of the cluster":
    discard refused(kubeconfig(extraCluster = "    insecure-skip-tls-verify: true\n"), "insecure-skip-tls-verify", "CA")
    discard refused(kubeconfig(extraCluster = "    proxy-url: http://p:3128\n"), "proxy")
    discard refused(kubeconfig(extraCluster = "    tls-server-name: x\n"), "tls-server-name")
    discard refused(kubeconfig(extraCluster = "    surprise: 1\n"), "surprise")
    # false asks for nothing that is not done
    check load(kubeconfig(extraCluster = "    insecure-skip-tls-verify: false\n")).apiBase == "https://10.0.0.1:6443"

  test "refused: a context with a key that is not known, data and a file for the same field":
    discard refused(kubeconfig(extraContext = "    extra: 1\n"), "extra")
    discard refused(kubeconfig(extraCluster = "    certificate-authority: x.pem\n"), "give one")
    discard refused(kubeconfig(extraUser = "    client-key: k.pem\n"), "give one")

  test "refused: bad base64, data that is not a PEM, a cluster or user that is missing, no current-context":
    discard refused(kubeconfig().replace(b64, "A$B"), "base64")
    discard refused(kubeconfig().replace(b64, encode("not a certificate")), "PEM")
    discard refused(kubeconfig(user = "nobody"), "the user \"nobody\"", "admin")
    discard refused(kubeconfig().replace("name: home", "name: away"), "the cluster \"home\"", "away")
    discard refused(kubeconfig().replace("current-context: admin@home\n", ""), "no current-context")
    discard refused(kubeconfig().replace("    server: https://10.0.0.1:6443/\n", ""), "no server")

  test "the YAML errors name the file and the line":
    let e = refused("clusters: [a, b]\n", "kubeconfig ", "line 1", "flow style")
    check dir / "config" in e
