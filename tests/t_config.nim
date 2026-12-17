import std/[os, strutils]
import unittest2
import kubeclient

let dir = getTempDir() / "kubeclient-t-config"

suite "config":
  setup:
    removeDir dir
    createDir dir
  teardown:
    delEnv("KUBERNETES_SERVICE_HOST")
    delEnv("KUBERNETES_SERVICE_PORT")
    removeDir dir

  test "a token over http to a remote server is warned about; loopback and https are not":
    check cleartextTokenWarning(ClusterConfig(apiBase: "http://10.0.0.1:8080", token: "t")).startsWith("kubeclient: warning:")
    check "clear text" in cleartextTokenWarning(ClusterConfig(apiBase: "http://api.example:8001", tokenFile: "/x"))
    check cleartextTokenWarning(ClusterConfig(apiBase: "http://10.0.0.1:8080")) == ""          # no token
    check cleartextTokenWarning(ClusterConfig(apiBase: "https://10.0.0.1:443", token: "t")) == ""
    for local in ["http://127.0.0.1:8001", "http://localhost:8001", "http://[::1]:8001", "http://127.1.2.3:80"]:
      check cleartextTokenWarning(ClusterConfig(apiBase: local, token: "t")) == ""

  test "in cluster":
    writeFile(dir / "token", "t")
    writeFile(dir / "ca.crt", "c")
    putEnv("KUBERNETES_SERVICE_HOST", "10.0.0.1")
    let cfg = inClusterConfig(dir)
    check cfg.apiBase == "https://10.0.0.1:443"
    check cfg.tokenFile == dir / "token"
    check cfg.caFile == dir / "ca.crt"

  test "IPv6 host is bracketed and the port is used":
    writeFile(dir / "token", "t")
    writeFile(dir / "ca.crt", "c")
    putEnv("KUBERNETES_SERVICE_HOST", "fd00::1")
    putEnv("KUBERNETES_SERVICE_PORT", "6443")
    check inClusterConfig(dir).apiBase == "https://[fd00::1]:6443"

  test "no host: not in a cluster":
    delEnv("KUBERNETES_SERVICE_HOST")
    expect KubeError: discard inClusterConfig(dir)

  test "no token file":
    putEnv("KUBERNETES_SERVICE_HOST", "10.0.0.1")
    writeFile(dir / "ca.crt", "c")
    var msg = ""
    try:
      discard inClusterConfig(dir)
    except KubeError as e:
      msg = e.msg
    check msg.endsWith("token")

  test "own namespace":
    check ownNamespace(dir) == ""
    writeFile(dir / "namespace", "ci\n")
    check ownNamespace(dir) == "ci"

  test "dev config strips the slash and sends no token":
    let cfg = devConfig("http://127.0.0.1:8001/")
    check cfg.apiBase == "http://127.0.0.1:8001"
    check cfg.tokenFile == ""
