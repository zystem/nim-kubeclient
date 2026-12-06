# How it works

**Why it exists.** Two programs (imagepin and the CiNim core) each had about 130 lines that read the ServiceAccount, build the REST paths and call the API server, and the copies were already different: only one paged the lists, only one had a swappable transport. This package is the one copy.

**Why a list reports `ok`.** A program that removes things because "nobody uses them" must know that it saw everything. `listAll` calls your callback for each object and returns `ok = false` when any page fails, so the callback may have seen only the first pages. Check `ok` before you act on a list.

**Why the token is read again.** A bound ServiceAccount token expires and the kubelet replaces the file. A token read once at start works for about an hour and then every call fails with 401.

**Why a request is sent twice after a failure.** The API server closes idle connections. On an exception the transport connects again and sends the request once more. This is safe for GET, for DELETE (404 means done) and for `create` (409 means it exists), which is how the calls are used here. It is not safe for a call that is not idempotent; this client has none.

**What it does not do.** No watch, no patch, no update (`PUT`), no kubeconfig file, no typed resources: objects are JSON (`yyjson`). Add a call when a second program needs it.
