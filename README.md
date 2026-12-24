# nim-kubeclient

[![OpenSSF Best Practices](https://www.bestpractices.dev/projects/18264/badge)](https://www.bestpractices.dev/projects/18264)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/zystem/nim-kubeclient/badge)](https://scorecard.dev/viewer/?uri=github.com/zystem/nim-kubeclient)

A small Kubernetes API client in Nim, with no dependency on `kubectl` or on OpenSSL: it lists objects page by page, and gets, creates, replaces, patches, applies and deletes them, from a Pod or from a kubeconfig.

**Use it** when a small Nim program needs a few calls to the API server and you want one tested place for the token, the CA, the client certificate, the paging and the error messages.

**Do not use it** when you need:
- **watch, informers, typed resources or a controller framework**: it has none of them;
- **a kubeconfig with an `exec` plugin or an `auth-provider`** (OIDC, EKS, GKE, AKS), with several files in `KUBECONFIG`, or with `insecure-skip-tls-verify: true`: it refuses them, with a `KubeError` that names the key (see [docs/reference.md](docs/reference.md));
- **an Ed25519 client key or certificate**: BearSSL has none, and it is refused with a `KubeError`.

## Parts

```
your program ──> Client ──> Transport ──> API server
                   │            │
              paths, paging   HTTP/1.1, TLS 1.3/1.2 by bearssl_tls,
              error messages  token read again for every request,
                              CA, client certificate, one reconnect
```

`Transport` is a plain proc type, so a test puts a fake in its place (see `tests/t_client.nim`); `TypedTransport` is the same with the Content-Type, for `patch` and `apply`.

## What it can do

| You want to | Call |
|---|---|
| know where the API server is and who you are | `inClusterConfig()` in a Pod; `kubeconfigConfig(path, context)` outside (a token or a client certificate); `devConfig(url, tokenFile)` for `kubectl proxy` or a test |
| list every object, page by page | `listAll` |
| read one object | `getObject` |
| make, replace, delete | `create`, `replace` (the whole object), `remove` |
| change a part of an object | `patch` (JSON merge patch), `apply` (server-side apply, with a field manager) |
| read the log of a Pod | `podLog` |

Every call answers with a result that says what happened (`oCreated`, `oExists`, `oConflict`, `oAbsent`, ...) and the `reason` of the server's Status; see [docs/reference.md](docs/reference.md).

## Try it (no cluster needed)

Needs `nim` 2.2 or newer, `nimble`, `python3`, and the packages from `kubeclient.nimble`.

```bash
nimble install --depsOnly
nim c --threads:on --mm:orc --path:src --out:build/list_pods examples/list_pods.nim
```

Start the fake API server (it picks a free port and writes it to a file) and run the example against it:

```bash
w=$(mktemp -d); echo good-1 > $w/token
python3 -I tests/fake_apiserver.py $w/port $w/seen &
KUBE_API_URL=http://127.0.0.1:$(cat $w/port) KUBE_TOKEN_FILE=$w/token build/list_pods
```

It prints (the server holds 5 Pods and gives 2 per page, so this was 3 requests):

```
p1
p2
p3
p4
p5
objects=5 ok=true
```

Stop the server with `kill %1`. This tries the paging and the token on a fake server; it is not a test of a real cluster. Next: [docs/how-it-works.md](docs/how-it-works.md), or run it on a real one (below).

## Use it

In a Pod (the ServiceAccount's token and CA are read from the files the cluster mounts):

```nim
import yyjson, kubeclient

let client = newClient(inClusterConfig())          # raises KubeError outside a cluster
let res = client.listAll(Pods, proc(pod: JsonVal) =
  echo pod["metadata"].getStr("name"))
if not res.ok:
  echo "incomplete list: ", res.error               # do not act on what you saw
```

Outside a cluster, from a kubeconfig (a Talos, kind or k3s file has a client certificate and no token):

```nim
let client = newClient(kubeconfigConfig())         # KUBECONFIG, else ~/.kube/config; its current-context
let other = newClient(kubeconfigConfig(context = "admin@home"))
```

Own a few fields of an object, next to other programs that change it:

```nim
let obj = """{"apiVersion":"v1","kind":"ConfigMap","metadata":{"name":"mine","namespace":"default"},"data":{"a":"1"}}"""
let r = client.apply(ConfigMaps, "default", "mine", obj, fieldManager = "my-program")
if r.outcome == oConflict:
  echo r.detail                                    # which fields another manager owns
```

A Pod needs RBAC for the calls you make (a Role and a RoleBinding for its ServiceAccount: `get`, `list`, `create`, `patch`, ... on the resources); that is the cluster's setting, not this package's. The `edit` ClusterRole in one namespace was enough for every call of `examples/api_demo.nim`.

Build with `--threads:on`; `-d:ssl` is not needed (TLS is BearSSL through `bearssl_tls`, compiled in; OpenSSL is not used). The thing to know about the install is in the table below.

## Ways to install

| Way | For | Note |
|---|---|---|
| `requires "https://github.com/zystem/nim-kubeclient#v0.5.2"` in your `.nimble` | the current release: a ServiceAccount or a kubeconfig, `patch` and `apply` (`v0.3.0` is the last one before the kubeconfig) | a tag, never a branch; nimble warns "underspecified version" for it |
| `requires "https://github.com/zystem/nim-kubeclient#<commit>"` | a change that is merged and not released yet | the full commit hash; the version is in `kubeclient.nimble` at that commit |
| a clone of this repository and `--path:src` | development of this package, the tests, the examples | `nimble test` |

It is not in the nimble package list: `nimble install kubeclient` by name does not work.

## Words

- **ServiceAccount token**: the file the cluster mounts into a Pod; it is rotated, so the client reads it again for every request.
- **CA file**: the certificate(s) of the authority that signed the API server's certificate (`ca.crt` of the ServiceAccount); the server is trusted only if it chains to one of them and names the host or IP address in the URL.
- **client certificate**: a certificate and key that a kubeconfig holds instead of a token (mutual TLS); RSA or ECDSA, not Ed25519.
- **continue token**: how the API server pages a list; if it expires (HTTP 410) the list is incomplete and must be started again.
- **field manager**: the name under which `apply` owns the fields it sets; another manager that sets one of them to another value makes a conflict.

## Documents

| You want to | Read |
|---|---|
| know how it works and what it does not do | [docs/how-it-works.md](docs/how-it-works.md) |
| look up a proc, a default or an error | [docs/reference.md](docs/reference.md) |
| know what was run and what was not | [docs/status.md](docs/status.md) |
| see what changed in a version | [CHANGELOG.md](CHANGELOG.md) |
| report a vulnerability | [SECURITY.md](SECURITY.md) |
| report a bug or send a change | [CONTRIBUTING.md](CONTRIBUTING.md) (and the [code of conduct](CODE_OF_CONDUCT.md)) |
| know who runs it and what the plan is | [GOVERNANCE.md](GOVERNANCE.md), [docs/roadmap.md](docs/roadmap.md) |
| run the tests | `nimble test` (writes JUnit XML to `build/test-results/`) |
| run the tests under the sanitizers | `nimble asan` (AddressSanitizer, UndefinedBehaviorSanitizer, LeakSanitizer; JUnit XML in `build/asan-results/`; `vm.mmap_rnd_bits` must be 28 or lower, check it with `python3 -I tools/check_mmap_rnd.py`) |
| fuzz the readers of a kubeconfig and of an HTTP answer | `nimble fuzz` (needs `clang`; builds `fuzz/fuzz_*.nim` with libFuzzer, ASan and UBSan, replays `fuzz/regress/` and `fuzz/corpus/`, fuzzes 60 s each; JUnit XML in `build/fuzz-results/`) |
| run the tests under ThreadSanitizer | `nimble tsan` (JUnit XML in `build/tsan-results/`; the same `vm.mmap_rnd_bits` limit; `tests/t_threads.nim` runs several threads, a client for each) |
