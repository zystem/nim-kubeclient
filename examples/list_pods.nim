## Lists the names of the Pods. In a cluster it uses the ServiceAccount of the
## Pod; with KUBE_API_URL set (kubectl proxy, or tests/fake_apiserver.py) it
## talks to that address, with the token in KUBE_TOKEN_FILE if there is one.
import std/os
import yyjson
import kubeclient

let url = getEnv("KUBE_API_URL")
let client =
  if url.len > 0: newClient(devConfig(url, getEnv("KUBE_TOKEN_FILE")))
  else: newClient(inClusterConfig())

proc show(pod: JsonVal) =
  echo pod["metadata"].getStr("name")

let res = client.listAll(Pods, show, pageSize = 2)
echo "objects=", res.objects, " ok=", res.ok
if not res.ok:
  stderr.writeLine "list failed: " & res.error
  quit(1)
