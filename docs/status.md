# Status

Run on 2026-12-06, Nim 2.4.0, Linux:

- `nimble test`: 26 tests in 4 programs, 0 failures (read from the JUnit XML in `build/test-results/`).
- The real transport against `tests/fake_apiserver.py` over plain HTTP: paging, token rotation, 401, 409, 404.
- `examples/list_pods.nim` against the fake server: the output shown in the README.

Not run:

- A real API server, in a cluster or with `kubectl proxy`.
- TLS and the CA file (`https` is not covered by any test).
- A rotated token on a real kubelet.
- Nim 2.2 (the `requires` floor); only 2.4.0 was used.
- Large lists, and a 410 on a continue token from a real server (tested with a fake answer only).
