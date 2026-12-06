## Runs every call of the client against an API server and prints what comes back.
## KUBE_API_URL, KUBE_TOKEN_FILE (and KUBE_CA_FILE for https) say where; in a cluster none is needed.
## It creates and deletes a ConfigMap `kubeclient-demo` and reads the log of the Pod `demo-log` in the namespace
## given by DEMO_NAMESPACE (default `default`); the Pod must exist and run.
import std/[os, strutils]
import yyjson
import kubeclient

let url = getEnv("KUBE_API_URL")
var cfg = if url.len > 0: devConfig(url, getEnv("KUBE_TOKEN_FILE")) else: inClusterConfig()
if url.len > 0:
  cfg.caFile = getEnv("KUBE_CA_FILE")
let client = newClient(cfg)
let ns = getEnv("DEMO_NAMESPACE", "default")

proc show(what: string; r: WriteResult) =
  echo what, ": ", r.outcome, " code=", r.code, " reason=", r.reason, (if r.detail.len > 0: " detail=" & r.detail else: "")

proc resourceVersion(body: string): string =
  var doc = readJson(body)
  defer: doc.close()
  doc.root()["metadata"].getStr("resourceVersion")

discard client.remove(ConfigMaps, ns, "kubeclient-demo")
show "create", client.create(ConfigMaps, ns, """{"apiVersion":"v1","kind":"ConfigMap","metadata":{"name":"kubeclient-demo"},"data":{"a":"1"}}""")
show "create again", client.create(ConfigMaps, ns, """{"apiVersion":"v1","kind":"ConfigMap","metadata":{"name":"kubeclient-demo"},"data":{"a":"1"}}""")
let got = client.getObject(ConfigMaps, ns, "kubeclient-demo")
let rv = resourceVersion(got.body)
show "replace", client.replace(ConfigMaps, ns, "kubeclient-demo",
  """{"apiVersion":"v1","kind":"ConfigMap","metadata":{"name":"kubeclient-demo","resourceVersion":"""" & rv & """"},"data":{"a":"2"}}""")
show "replace with the old resourceVersion", client.replace(ConfigMaps, ns, "kubeclient-demo",
  """{"apiVersion":"v1","kind":"ConfigMap","metadata":{"name":"kubeclient-demo","resourceVersion":"""" & rv & """"},"data":{"a":"3"}}""")
show "replace of a missing object", client.replace(ConfigMaps, ns, "kubeclient-nope", """{"apiVersion":"v1","kind":"ConfigMap","metadata":{"name":"kubeclient-nope"}}""")
let missing = client.getObject(ConfigMaps, ns, "kubeclient-nope")
echo "get of a missing object: found=", missing.found, " reason=", missing.reason, " error=", missing.error
let log = client.podLog(ns, "demo-log", tailLines = 3)
echo "log tail 3: found=", log.found, " error=", log.error, " body=", log.body.len, " bytes: ", log.body.splitLines
let whole = client.podLog(ns, "demo-log", tailLines = -1, limitBytes = 12)
echo "log limitBytes 12: ", whole.body.len, " bytes"
let nopod = client.podLog(ns, "no-such-pod")
echo "log of a missing pod: found=", nopod.found, " reason=", nopod.reason
show "remove with grace 0 and foreground", client.remove(ConfigMaps, ns, "kubeclient-demo", gracePeriodSeconds = 0, propagationPolicy = "Foreground")
show "remove again", client.remove(ConfigMaps, ns, "kubeclient-demo")
let denied = client.getObject(Secrets, ns, "x")
echo "get with the rights of the token: found=", denied.found, " reason=", denied.reason, " error=", denied.error
