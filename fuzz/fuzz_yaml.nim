## Fuzz target: the YAML reader of a kubeconfig (`parseYamlSubset`). The bytes are any text.
##
## It checks, besides "no crash": the only exception is YamlError; every node has a line of 1 or
## more; a mapping has no repeated key; and what was read, written in a canonical form and read
## again, is the same tree (the writer below is the check's own, not the package's).
import std/strutils
include harness
import ../src/kubeclient/kubeyaml

proc quote(s: string): string =
  result = "\""
  for c in s:
    case c
    of '\\': result.add "\\\\"
    of '"': result.add "\\\""
    of '\n': result.add "\\n"
    of '\t': result.add "\\t"
    of '\r': result.add "\\r"
    else: result.add c
  result.add "\""

proc check(n: Node) =
  if n == nil: fault("a nil node")
  if n.line < 1: fault("a node with line " & $n.line)
  case n.kind
  of nkScalar: discard
  of nkSeq:
    for i in n.items: check i
  of nkMap:
    for i, (k, v) in n.pairs:
      for j in 0 ..< i:
        if n.pairs[j][0] == k: fault("the key " & k.escape & " is twice in a mapping")
      check v

proc dump(n: Node; indent: int; o: var string) =
  let pad = repeat(' ', indent)
  case n.kind
  of nkScalar: o.add pad & quote(n.text) & "\n"   # only inside a list or a mapping, see below
  of nkSeq:
    for item in n.items:
      o.add pad & "-"
      case item.kind
      of nkScalar: o.add " " & quote(item.text) & "\n"
      of nkSeq:
        if item.items.len == 0: o.add " []\n" else: (o.add "\n"; dump(item, indent + 2, o))
      of nkMap:
        if item.pairs.len == 0: o.add " {}\n" else: (o.add "\n"; dump(item, indent + 2, o))
  of nkMap:
    for (k, v) in n.pairs:
      o.add pad & quote(k) & ":"
      case v.kind
      of nkScalar: o.add " " & quote(v.text) & "\n"
      of nkSeq:
        if v.items.len == 0: o.add " []\n" else: (o.add "\n"; dump(v, indent + 2, o))
      of nkMap:
        if v.pairs.len == 0: o.add " {}\n" else: (o.add "\n"; dump(v, indent + 2, o))

proc same(a, b: Node): bool =
  if a.kind != b.kind: return false
  case a.kind
  of nkScalar: a.text == b.text
  of nkSeq:
    if a.items.len != b.items.len: return false
    for i in 0 ..< a.items.len:
      if not same(a.items[i], b.items[i]): return false
    true
  of nkMap:
    if a.pairs.len != b.pairs.len: return false
    for i in 0 ..< a.pairs.len:
      if a.pairs[i][0] != b.pairs[i][0] or not same(a.pairs[i][1], b.pairs[i][1]): return false
    true

proc fuzzOne(data: string) =
  var tree: Node
  try: tree = parseYamlSubset(data)
  except YamlError as e:
    if not e.msg.startsWith("line "): fault("a YamlError that does not name the line: " & e.msg)
    return
  check tree
  if tree.kind == nkScalar: fault("the root is a scalar")
  var text = ""
  dump(tree, 0, text)
  var again: Node
  try: again = parseYamlSubset(text)
  except YamlError as e: fault("the written tree is refused: " & e.msg & "\n--- written:\n" & text)
  if not same(tree, again): fault("read, written and read again is another tree\n--- written:\n" & text)
