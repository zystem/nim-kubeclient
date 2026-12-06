# How it works

**Why it exists.** Two programs (imagepin and the CiNim core) each had about 130 lines that read the ServiceAccount, build the REST paths and call the API server, and the copies were already different: only one paged the lists, only one had a swappable transport. This package is the one copy.

**Why a list reports `ok`.** A program that removes things because "nobody uses them" must know that it saw everything. `listAll` calls your callback for each object and returns `ok = false` when any page fails, so the callback may have seen only the first pages. Check `ok` before you act on a list.

**Why the token is read again.** A bound ServiceAccount token expires and the kubelet replaces the file. A token read once at start works for about an hour and then every call fails with 401.

**Why every request has its own connection, and is sent twice after a failure.** A connection that is kept meets the server's idle time or request limit, and Nim 2.2's `std/net` `send` then loops for ever when it writes the body of a request to the closed socket (fixed in Nim 2.4). The transport connects again for each request (a handshake of a few milliseconds is the price) and, if the request fails, sends it once more. This is safe for GET, for DELETE (404 means done) and for `create` (409 means it exists), which is how the calls are used here. It is not safe for a call that is not idempotent; this client has none.

**Why `replace` does not retry a conflict.** A PUT of a whole object is a decision about what the object should be, and only the caller knows how to merge a newer version. The client reports `oConflict` with the reason and the message of the server. One case needs care: the transport sends a failed request once more, so a PUT that the server accepted but whose answer was lost comes back as a conflict the second time.

**What it does not do.** No watch, no patch, no kubeconfig file, no typed resources: objects are JSON (`yyjson`). Add a call when a second program needs it.
