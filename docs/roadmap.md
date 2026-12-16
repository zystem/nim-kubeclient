# Roadmap (December 2026 to December 2027)

What the project intends to do and not do in the next year. It is the plan of one maintainer, not a promise: items move when a user's need or a security problem asks for it. Done work is in [CHANGELOG.md](../CHANGELOG.md); what was run is in [status.md](status.md).

## Intends to do

1. **Releases that can be checked**: a release workflow that builds from a clean tree, a signed tag, and a signed provenance of the files (GitHub artifact attestations), with the way to verify it written in the docs; tags `v0.4.0`, `v0.5.0` and `v0.5.1` are not made yet.
2. **Take `bearssl_tls` by its name** from the nimble registry (the package is in the list since 2026-12-15) instead of a commit, after the programs that share the pin (nimgrpc, CiNim) can move together.
3. **More faults found early**: longer fuzz runs (hours, weekly in CI), a measured statement coverage of the tests, and a regression test for every fixed fault.
4. **Real clusters**: more runs on real servers (TLS 1.2, a client certificate on a server that asks for one, `patch` of custom resources and lists), recorded in [status.md](status.md) with the date.
5. **A second maintainer**, and an organisation with two owners that holds the repository, so that the project can go on if one person cannot ([GOVERNANCE.md](../GOVERNANCE.md)). It depends on a person who wants to do it.
6. **Badges**: the OpenSSF Best Practices badge at "passing", then "silver" as far as the project can honestly meet it (continuity of access cannot be met by one person).

## Considers (no date)

- A `watch` call (streams of events), if a program of the user needs it.
- Reading a kubeconfig that holds an `exec` plugin: today it is refused on purpose, because it would run a program.

## Does not intend to do

- Typed resources, informers or a controller framework: the package stays a small client.
- `insecure-skip-tls-verify`, impersonation or a proxy: refused with a message that says why.
- A web interface or a command-line program: it is a library.
