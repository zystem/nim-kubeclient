## A strict reader for the YAML that `kubectl` writes in a kubeconfig, and for nothing more.
##
## What it reads: block mappings and block lists (a list may sit at the indent of its key, as
## kubectl writes it), plain, 'single' and "double" quoted scalars, comments, an empty `[]` or `{}`,
## and one `---` at the start. Anything else is refused with the line number, never read as
## something it is not: other flow style, anchors and aliases, tags, block scalars (`|`, `>`),
## values over several lines, a tab in the indent, a repeated key, a second document.
## This is not a YAML library; kubeclient uses it only for `kubeconfigConfig`.
import std/strutils

type
  YamlError* = object of CatchableError
    ## The text is "line N: what".

  NodeKind* = enum nkScalar, nkSeq, nkMap
  Node* = ref object
    line*: int
    case kind*: NodeKind
    of nkScalar:
      text*: string
      quoted*: bool
    of nkSeq:
      items*: seq[Node]
    of nkMap:
      pairs*: seq[(string, Node)]

  Line = object
    no, indent: int
    text: string

  Parser = object
    lines: seq[Line]
    pos: int
    depth: int

const MaxDepth* = 64
  ## How deep a mapping or a list may sit in another. A kubeconfig has about six levels; the limit
  ## is there because the reader calls itself for each level, and a text of 20000 nested lines
  ## would end the program with a stack overflow instead of an error.

proc fail(line: int; msg: string) {.noreturn.} =
  raise newException(YamlError, "line " & $line & ": " & msg)

proc get*(n: Node; key: string): Node =
  ## The value of `key` in a mapping; nil when there is none (or `n` is not a mapping).
  if n == nil or n.kind != nkMap: return nil
  for (k, v) in n.pairs:
    if k == key: return v

proc quotedEnd(s: string): int =
  ## `s` starts with a quote: the index of the closing one, -1 when there is none.
  let q = s[0]
  var i = 1
  while i < s.len:
    if q == '"' and s[i] == '\\': i += 2; continue
    if s[i] == q:
      if q == '\'' and i + 1 < s.len and s[i + 1] == '\'': i += 2; continue   # '' is a quote
      return i
    inc i
  -1

proc unquote(s: string; line: int): string =
  ## `s` is a whole quoted scalar.
  let e = quotedEnd(s)
  if e < 0: fail(line, "a quote is not closed")
  if e != s.high: fail(line, "text after the closing quote")
  let body = s[1 ..< e]
  if s[0] == '\'': return body.replace("''", "'")
  var i = 0
  while i < body.len:
    if body[i] == '\\':
      inc i
      case body[i]
      of '\\': result.add '\\'
      of '"': result.add '"'
      of '/': result.add '/'
      of 'n': result.add '\n'
      of 't': result.add '\t'
      of 'r': result.add '\r'
      else: fail(line, "the escape \\" & body[i] & " is not supported")
    else:
      result.add body[i]
    inc i

proc stripComment(s: string): string =
  var i = 0
  var q = '\0'
  while i < s.len:
    let ch = s[i]
    if q == '"':
      if ch == '\\': inc i
      elif ch == '"': q = '\0'
    elif q == '\'':
      if ch == '\'': q = '\0'      # '' closes and opens again: the same
    elif (ch == '"' or ch == '\'') and (i == 0 or s[i - 1] == ' '):
      q = ch
    elif ch == '#' and (i == 0 or s[i - 1] in {' ', '\t'}):
      return s[0 ..< i]
    inc i
  s

proc isSeqItem(t: string): bool = t == "-" or t.startsWith("- ")

proc findColon(t: string): int =
  ## The colon that ends a key at the start of `t`; -1 when `t` is not a `key: value` line.
  if t[0] in {'"', '\''}:
    let e = quotedEnd(t)
    if e < 0: return -1
    var i = e + 1
    while i < t.len and t[i] == ' ': inc i
    if i < t.len and t[i] == ':' and (i + 1 == t.len or t[i + 1] == ' '): return i
    return -1
  for i in 0 ..< t.len:
    if t[i] == ':' and (i + 1 == t.len or t[i + 1] == ' '): return i
  -1

proc refuseIndicator(t: string; line: int) =
  case t[0]
  of '|', '>': fail(line, "a block scalar (| or >) is not supported")
  of '&', '*': fail(line, "anchors and aliases are not supported")
  of '!': fail(line, "tags are not supported")
  of '%', '@', '`': fail(line, "a value that starts with " & $t[0] & " is not supported")
  else: discard
  if t.startsWith("? "): fail(line, "a complex key is not supported")

proc scalarNode(t: string; line: int): Node =
  ## A value after `key:` or `- `: not empty.
  if t[0] in {'"', '\''}:
    # `unquote` first: an exception inside the constructor would leak the half-built object (ORC)
    let text = unquote(t, line)
    return Node(kind: nkScalar, line: line, text: text, quoted: true)
  if t == "[]": return Node(kind: nkSeq, line: line)
  if t == "{}": return Node(kind: nkMap, line: line)
  if t[0] in {'[', '{'}: fail(line, "flow style is not supported (only [] and {} for an empty one)")
  refuseIndicator(t, line)
  if t.startsWith("- "): fail(line, "a list item where a value is expected")
  if ": " in t or t.endsWith(":"): fail(line, "a colon inside a plain value: quote it")
  Node(kind: nkScalar, line: line, text: (if t in ["~", "null"]: "" else: t))

proc nullNode(line: int): Node = Node(kind: nkScalar, line: line, text: "")

proc parseBlock(p: var Parser; indent: int): Node

proc enter(p: var Parser) =
  ## Every list and mapping is a level, however it is written (a list at the indent of its key too).
  if p.depth >= MaxDepth:
    fail(p.lines[p.pos].no, "nested more than " & $MaxDepth & " levels deep")
  inc p.depth

proc parseSeq(p: var Parser; indent: int): Node =
  p.enter()
  defer: dec p.depth
  result = Node(kind: nkSeq, line: p.lines[p.pos].no)
  while p.pos < p.lines.len:
    let ln = p.lines[p.pos]
    if ln.indent < indent: break
    if ln.indent > indent: fail(ln.no, "unexpected indentation")
    if not isSeqItem(ln.text): break          # a key at this indent ends the list
    var k = 1
    while k < ln.text.len and ln.text[k] == ' ': inc k
    let rest = ln.text[k .. ^1]
    if rest.len == 0:
      inc p.pos
      if p.pos < p.lines.len and p.lines[p.pos].indent > indent:
        result.items.add p.parseBlock(p.lines[p.pos].indent)
      else:
        result.items.add nullNode(ln.no)
    elif isSeqItem(rest) or findColon(rest) >= 0:
      # a block that starts on this line: its indent is where `rest` starts
      p.lines[p.pos].indent = indent + k
      p.lines[p.pos].text = rest
      result.items.add p.parseBlock(indent + k)
    else:
      inc p.pos
      result.items.add scalarNode(rest, ln.no)

proc parseMap(p: var Parser; indent: int): Node =
  p.enter()
  defer: dec p.depth
  result = Node(kind: nkMap, line: p.lines[p.pos].no)
  while p.pos < p.lines.len:
    let ln = p.lines[p.pos]
    if ln.indent < indent: break
    if ln.indent > indent: fail(ln.no, "unexpected indentation")
    if isSeqItem(ln.text): fail(ln.no, "a list item where a key is expected")
    if ln.text.startsWith("? "): fail(ln.no, "a complex key is not supported")
    let colon = findColon(ln.text)
    if colon < 0: fail(ln.no, "expected `key: value`")
    var key = ln.text[0 ..< colon].strip()
    if key.len == 0: fail(ln.no, "an empty key")
    if key[0] in {'"', '\''}: key = unquote(key, ln.no)
    else: refuseIndicator(key, ln.no)
    for (k, _) in result.pairs:
      if k == key: fail(ln.no, "the key " & key.escape & " is repeated")
    let rest = ln.text[colon + 1 .. ^1].strip()
    inc p.pos
    # the value first, then the pair: an exception inside a tuple constructor leaks what it had built (ORC)
    var value: Node
    if rest.len > 0:
      value = scalarNode(rest, ln.no)
    elif p.pos < p.lines.len and p.lines[p.pos].indent > indent:
      value = p.parseBlock(p.lines[p.pos].indent)
    elif p.pos < p.lines.len and p.lines[p.pos].indent == indent and isSeqItem(p.lines[p.pos].text):
      value = p.parseSeq(indent)     # kubectl: the list at the indent of its key
    else:
      value = nullNode(ln.no)
    result.pairs.add (key, value)

proc parseBlock(p: var Parser; indent: int): Node =
  if isSeqItem(p.lines[p.pos].text): p.parseSeq(indent) else: p.parseMap(indent)

proc parseYamlSubset*(src: string): Node =
  ## The one document of `src`; an empty text is an empty mapping. Raises YamlError.
  var p: Parser
  var first = true
  var no = 0
  for raw in src.replace("\r", "").split('\n'):
    inc no
    var line = raw
    if no == 1 and line.startsWith("\xEF\xBB\xBF"): line = line[3 .. ^1]
    var ind = 0
    while ind < line.len and line[ind] == ' ': inc ind
    if ind < line.len and line[ind] == '\t': fail(no, "a tab in the indent")
    let t = stripComment(line).strip(leading = false)
    let text = t[min(ind, t.len) .. ^1]
    if text.len == 0: continue
    if text == "---":
      if not first: fail(no, "more than one document is not supported")
      first = false
      continue
    if text == "..." or text.startsWith("--- "): fail(no, "document markers other than a first `---` are not supported")
    first = false
    p.lines.add Line(no: no, indent: ind, text: text)
  if p.lines.len == 0: return Node(kind: nkMap, line: 1)
  result = p.parseBlock(p.lines[0].indent)
  if p.pos < p.lines.len: fail(p.lines[p.pos].no, "unexpected content")
