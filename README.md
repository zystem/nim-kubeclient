# nim-kubeclient

A small Kubernetes API client in Nim for programs that run inside a cluster: it reads the Pod's ServiceAccount, lists objects page by page, and gets, creates and deletes them.

**Use it** when a small Nim program needs a few calls to the API server and you want one tested place for the token, the CA, the paging and the error messages.
**Do not use it** when you need watch, informers, typed resources or a controller framework: it has none of them. It reads a kubeconfig only in the way `kubeconfigConfig` says (token or client certificate; no `exec` plugins, no `auth-provider`, no merging of several files, no YAML flow style such as `{cluster: a, user: b}`: a file written that way is refused with a `KubeError` that names the line; write it in block style, as `kubectl` does, e.g. with `kubectl config view --raw --flatten > file`).

## Parts

```
your program ──> Client ──> Transport ──> API server
                   │            │
              paths, paging   HTTP/1.1, TLS 1.3/1.2 by bearssl_tls,
              error messages  token read again for every request,
                              CA file, one reconnect
```

`Transport` is a plain proc type, so a test puts a fake in its place (see `tests/t_client.nim`); `TypedTransport` is the same with the Content-Type, for `patch` and `apply`.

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

Stop the server with `kill %1`. Next: [docs/how-it-works.md](docs/how-it-works.md).

## Use it

```nim
import yyjson, kubeclient

let client = newClient(inClusterConfig())          # raises KubeError outside a cluster
let res = client.listAll(Pods, proc(pod: JsonVal) =
  echo pod["metadata"].getStr("name"))
if not res.ok:
  echo "incomplete list: ", res.error               # do not act on what you saw
```

Build with `--threads:on`; `-d:ssl` is not needed (TLS is BearSSL through `bearssl_tls`, compiled in; OpenSSL is not used). Add to your `.nimble`: `requires "https://github.com/zystem/nim-kubeclient#v0.3.0"` (a tag, never a branch; nimble warns "underspecified version" for it).

## Words

- **ServiceAccount token**: the file the cluster mounts into a Pod; it is rotated, so the client reads it again for every request.
- **CA file**: the certificate(s) of the authority that signed the API server's certificate (`ca.crt` of the ServiceAccount); the server is trusted only if it chains to one of them and names the host or IP address in the URL.
- **continue token**: how the API server pages a list; if it expires (HTTP 410) the list is incomplete and must be started again.

## Documents

| You want to | Read |
|---|---|
| know how it works and what it does not do | [docs/how-it-works.md](docs/how-it-works.md) |
| look up a proc, a default or an error | [docs/reference.md](docs/reference.md) |
| know what was run and what was not | [docs/status.md](docs/status.md) |
| run the tests | `nimble test` (writes JUnit XML to `build/test-results/`) |
| run the tests under the sanitizers | `nimble asan` (AddressSanitizer, UndefinedBehaviorSanitizer, LeakSanitizer; JUnit XML in `build/asan-results/`; `vm.mmap_rnd_bits` must be 28 or lower, check it with `python3 -I tools/check_mmap_rnd.py`) |
| run the tests under ThreadSanitizer | `nimble tsan` (JUnit XML in `build/tsan-results/`; the same `vm.mmap_rnd_bits` limit; `tests/t_threads.nim` runs several threads, a client for each) |
