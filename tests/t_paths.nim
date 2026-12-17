import unittest2
import kubeclient

suite "paths":
  test "core group, namespaced":
    check collectionPath(Pods, "dev") == "/api/v1/namespaces/dev/pods"
    check objectPath(Pods, "dev", "web-1") == "/api/v1/namespaces/dev/pods/web-1"

  test "named group":
    check collectionPath(CronJobs, "ci") == "/apis/batch/v1/namespaces/ci/cronjobs"
    check collectionPath(Deployments) == "/apis/apps/v1/deployments"

  test "cluster-wide resource ignores the namespace":
    check collectionPath(Namespaces) == "/api/v1/namespaces"
    check objectPath(Namespaces, "", "dev") == "/api/v1/namespaces/dev"

  test "a custom resource":
    let r = resource("cilium.io", "v2", "ciliumnetworkpolicies")
    check collectionPath(r, "x") == "/apis/cilium.io/v2/namespaces/x/ciliumnetworkpolicies"

  test "bad names are refused, not sent":
    expect ValueError: discard collectionPath(Pods, "../kube-system")
    expect ValueError: discard objectPath(Pods, "dev", "a/b")
    expect ValueError: discard objectPath(Pods, "dev", "")
    expect ValueError: discard objectPath(Pods, "", "web")
    expect ValueError: discard objectPath(Pods, "Dev", "web")

  test "a name of dots, or one that starts or ends with a dash or a dot, is refused (the path would climb)":
    for bad in [".", "..", "-a", "a-", ".a", "a."]:
      expect ValueError: discard objectPath(Pods, "dev", bad)
      expect ValueError: discard collectionPath(Pods, bad)
    check objectPath(Pods, "dev", "a.b-c") == "/api/v1/namespaces/dev/pods/a.b-c"
    check objectPath(Pods, "dev", "a") == "/api/v1/namespaces/dev/pods/a"

  test "list query is encoded":
    check listQuery(200, "", "", "") == "?limit=200"
    check listQuery(5, "a b+c", "app=x,tier in (a,b)", "") ==
      "?limit=5&continue=a+b%2Bc&labelSelector=app%3Dx%2Ctier+in+%28a%2Cb%29"
    check listQuery(5, "", "", "status.phase=Running") ==
      "?limit=5&fieldSelector=status.phase%3DRunning"
