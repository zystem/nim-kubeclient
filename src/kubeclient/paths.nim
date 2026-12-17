## REST paths of the resources.

import std/uri

type
  Resource* = object
    group*, version*, plural*: string   ## group "" is the core group
    namespaced*: bool

func resource*(group, version, plural: string; namespaced = true): Resource =
  Resource(group: group, version: version, plural: plural, namespaced: namespaced)

const
  Namespaces* = Resource(version: "v1", plural: "namespaces")
  Pods* = Resource(version: "v1", plural: "pods", namespaced: true)
  Secrets* = Resource(version: "v1", plural: "secrets", namespaced: true)
  ConfigMaps* = Resource(version: "v1", plural: "configmaps", namespaced: true)
  ServiceAccounts* = Resource(version: "v1", plural: "serviceaccounts", namespaced: true)
  Deployments* = Resource(group: "apps", version: "v1", plural: "deployments", namespaced: true)
  StatefulSets* = Resource(group: "apps", version: "v1", plural: "statefulsets", namespaced: true)
  DaemonSets* = Resource(group: "apps", version: "v1", plural: "daemonsets", namespaced: true)
  ReplicaSets* = Resource(group: "apps", version: "v1", plural: "replicasets", namespaced: true)
  Jobs* = Resource(group: "batch", version: "v1", plural: "jobs", namespaced: true)
  CronJobs* = Resource(group: "batch", version: "v1", plural: "cronjobs", namespaced: true)

func isValidName(s: string): bool =
  ## What Kubernetes allows in a name (DNS subdomain) and a namespace: lower-case letters, digits,
  ## `-` and `.`, and it starts and ends with a letter or a digit (so `.` and `..` are no name: they
  ## would make the path point at the object's parent).
  if s.len == 0 or s.len > 253:
    return false
  if s[0] notin {'a'..'z', '0'..'9'} or s[^1] notin {'a'..'z', '0'..'9'}:
    return false
  for c in s:
    if c notin {'a'..'z', '0'..'9', '-', '.'}:
      return false
  true

func apiPrefix(r: Resource): string =
  if r.group.len == 0: "/api/" & r.version
  else: "/apis/" & r.group & "/" & r.version

func collectionPath*(r: Resource; namespace = ""): string =
  ## `namespace` "" lists across all namespaces (or is the only choice for a
  ## cluster-wide resource). Raises ValueError for a bad namespace.
  if r.namespaced and namespace.len > 0:
    if not isValidName(namespace):
      raise newException(ValueError, "bad namespace '" & namespace & "'")
    r.apiPrefix & "/namespaces/" & namespace & "/" & r.plural
  else:
    r.apiPrefix & "/" & r.plural

func objectPath*(r: Resource; namespace, name: string): string =
  ## Raises ValueError for a bad name, or when a namespaced resource has no
  ## namespace.
  if not isValidName(name):
    raise newException(ValueError, "bad name '" & name & "'")
  if r.namespaced and namespace.len == 0:
    raise newException(ValueError, r.plural & " needs a namespace")
  collectionPath(r, namespace) & "/" & name

func listQuery*(limit: int; cont, labelSelector, fieldSelector: string): string =
  result = "?limit=" & $limit
  if cont.len > 0:
    result &= "&continue=" & encodeUrl(cont)
  if labelSelector.len > 0:
    result &= "&labelSelector=" & encodeUrl(labelSelector)
  if fieldSelector.len > 0:
    result &= "&fieldSelector=" & encodeUrl(fieldSelector)
