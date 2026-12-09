# helper-call.awk — reads a Bash command (stdin) the way the dev plugin's decision helpers read their
# arguments, so the permission prompt names exactly what the call decides (0.9.1, from Yagil's 0.9.5
# review). Used by hooks/pre-tool-use.sh. POSIX awk (BSD, mawk, gawk): no gensub, no arrays of arrays.
#
# The command is split into words the way the shell would (quotes, backslashes, `\`+newline) and
# into simple commands at ; & | newline > < ( ). A word whose last path part is one of the helper
# scripts starts a helper call; its arguments are the words after it in the same simple command.
# Each helper is read like its own CLI (0.9.5 source):
#   bug-transition, qa-handoff-gate  positionals + `--flag value` / `--flag=value`, last one wins
#                                    (qa-handoff-gate: every --ack-major kept)
#   work-approval, lifecycle-lock    args[0] = command, args[1] = path / work; flags: first exact
#                                    `--flag`, value = the next word (`--flag=value` isn't read)
#   edit-approval                    as above, then the first `--flag=value`; work = args[1] unless
#                                    it starts with --
#
# Output, one "key<TAB>value" per line:
#   calls  <n>   state-changing helper calls found (apply / approve / expand / recover)
#   then, for the first such call only: script, cmd, transition, work, plan, to, files, file,
#   boundary, trigger, task, ack (space-separated), by, reason, token, and
#   dynamic 1 when the words the helper gets may differ from the text (the caller then shows no
#   values): anywhere in the command $ ` (expansions, functions — except ${CLAUDE_PLUGIN_ROOT}, the
#   dev plugin's own script path), { [ * ? (brace / glob), a word
#   starting with ~ or # (home, comment), quotes that don't close; a redirection < > in the helper's
#   own simple command (bash reads words after it); or a helper name in the text that isn't a word
#   of its own (inside bash -c '…', eval, a here-doc) — something is hidden; a control character.
#   unsure 1 when a helper may be called with a subcommand Guardian can't see: the word in that
#   position is built at run time or missing (xargs, "$@"), or a helper name that isn't a word of
#   its own meets $ ` globs or xargs — the caller asks (or denies where no prompt shows).

function flush() {
  if (intok) { nt++; tok[nt] = cur; tseg[nt] = seg; tdyn[nt] = wd; if (cur == "xargs") xg = 1 }
  cur = ""; intok = 0; wd = 0
}
# helper-name words in the whole command (counted once, before the calls are read)
function nhelpers(    t, b, k) {
  k = 0
  for (t = 1; t <= nt; t++) {
    b = tolower(tok[t]); sub(/.*[\/\\]/, "", b); sub(/\.ts$/, "", b)
    if (b == "bug-transition" || b == "work-approval" || b == "edit-approval" || b == "qa-handoff-gate" || b == "lifecycle-lock") k++
  }
  return k
}
# at s[i]: ${CLAUDE_PLUGIN_ROOT} or $CLAUDE_PLUGIN_ROOT (not a longer name) → its length, else 0.
# It only says where the plugin's script lives (the dev plugin's documented call form) — the words
# the helper gets don't depend on it — so it isn't "dynamic".
function proot(i,    r) {
  if (substr(s, i, 21) == "${CLAUDE_PLUGIN_ROOT}") return 21
  r = substr(s, i + 19, 1)
  if (substr(s, i, 19) == "$CLAUDE_PLUGIN_ROOT" && r !~ /[A-Za-z0-9_]/) return 19
  return 0
}
function clean(v) { gsub(/[\t\r\n]+/, " ", v); return v }
function out(k, v) { if (v != "") printf "%s\t%s\n", k, clean(v) }
# first exact --name in a[1..m]: its next word; eq=1 (edit-approval): else the first --name=value
function first(name, eq,    i) {
  for (i = 1; i <= m; i++) if (a[i] == "--" name) return (i < m ? a[i + 1] : "")
  if (eq) for (i = 1; i <= m; i++) if (index(a[i], "--" name "=") == 1) return substr(a[i], length(name) + 4)
  return ""
}

BEGIN { seg = 0; nt = 0; cur = ""; intok = 0; s = "" }
{ s = s $0 "\n" }
END {
  n = length(s); q = ""
  for (i = 1; i <= n; i++) {
    c = substr(s, i, 1)
    if (c < " " && c != "\t" && c != "\n") dyn = 1   # a control character: the helper's words may differ
    if (q == "'") { if (c == "'") q = ""; else cur = cur c; continue }
    if (q == "\"") {
      if (c == "\\" && i < n) {
        d = substr(s, i + 1, 1)
        if (d == "\"" || d == "\\" || d == "$" || d == "`") { cur = cur d; i++; continue }
        if (d == "\n") { i++; continue }
      }
      if (c == "\"") { q = ""; continue }
      if (c == "$" && (k = proot(i))) { cur = cur substr(s, i, k); i += k - 1; continue }
      if (c == "$" || c == "`") { dyn = 1; wd = 1 }
      cur = cur c; continue
    }
    if (c == "\\") { d = substr(s, i + 1, 1); i++; if (d != "\n") { cur = cur d; intok = 1 }; continue }
    if (c == "'" || c == "\"") { q = c; intok = 1; continue }
    if (!intok && (c == "#" || c == "~")) { dyn = 1; wd = 1 }
    if (c == " " || c == "\t") { flush(); continue }
    if (c == ">" || c == "<") { flush(); redir[seg] = 1; continue }
    if (c == ";" || c == "&" || c == "|" || c == "\n" || c == "(" || c == ")") { flush(); seg++; continue }
    if (c == "$" && (k = proot(i))) { cur = cur substr(s, i, k); i += k - 1; intok = 1; continue }
    if (c == "$" || c == "`" || c == "*" || c == "?" || c == "{" || c == "[") { dyn = 1; wd = 1 }
    cur = cur c; intok = 1
  }
  flush()
  if (q != "") dyn = 1
  # every helper name in the text must be a word of its own, or a call is hidden in a string
  low = tolower(s); named = 0
  while (match(low, /(bug-transition|work-approval|edit-approval|qa-handoff-gate|lifecycle-lock)/)) { named++; low = substr(low, RSTART + RLENGTH) }

  calls = 0; found = 0
  for (t = 1; t <= nt; t++) {
    b = tolower(tok[t]); sub(/.*[\/\\]/, "", b); sub(/\.ts$/, "", b)
    if (b != "bug-transition" && b != "work-approval" && b != "edit-approval" && b != "qa-handoff-gate" && b != "lifecycle-lock") continue
    m = 0; split("", a)
    for (u = t + 1; u <= nt && tseg[u] == tseg[t]; u++) a[++m] = tok[u]
    # positionals + flags, style A (bug-transition, qa-handoff-gate)
    np = 0; split("", pos); split("", fl); acks = ""
    if (b == "bug-transition" || b == "qa-handoff-gate") {
      for (i = 1; i <= m; i++) {
        if (a[i] ~ /^--[a-z-]+(=|$)/ && index(a[i], "\n") == 0) {
          name = substr(a[i], 3); eq = index(name, "=")
          if (eq) { val = substr(name, eq + 1); name = substr(name, 1, eq - 1) }
          else { val = (i < m ? a[i + 1] : ""); i++ }
          if (b == "qa-handoff-gate" && name == "ack-major") acks = acks (acks == "" ? "" : " ") val
          else fl[name] = val
        } else pos[++np] = a[i]
      }
      sc = tolower(pos[1])
      first_dyn = 0; for (i = 1; i <= m; i++) if (a[i] !~ /^--/) { first_dyn = tdyn[t + i]; break }
    } else { sc = tolower(a[1]); first_dyn = (m ? tdyn[t + 1] : 0) }
    # the word in subcommand position is built at run time, or missing (xargs, "$@") → can't tell
    if (first_dyn || m == 0) unsure = 1
    mut = (b == "bug-transition" && sc == "apply") || (b == "work-approval" && sc == "approve") ||
          (b == "edit-approval" && (sc == "approve" || sc == "expand")) ||
          (b == "qa-handoff-gate" && sc == "approve") || (b == "lifecycle-lock" && sc == "recover")
    if (!mut) continue
    calls++
    if (found) continue
    found = 1
    print "script\t" b
    nl_in = 0; for (i = 1; i <= m; i++) if (index(a[i], "\n")) nl_in = 1
    if (dyn || nl_in || redir[tseg[t]] || named > nhelpers()) { print "dynamic\t1"; continue }
    if (b == "bug-transition") {
      out("cmd", pos[1]); out("transition", pos[2]); out("work", pos[3])
      out("to", fl["to"]); out("files", fl["files"]); out("file", fl["file"])
      out("boundary", fl["boundary"]); out("trigger", fl["trigger"])
      out("by", fl["by"]); out("reason", fl["reason"]); out("token", fl["expect"])
    } else if (b == "qa-handoff-gate") {
      out("cmd", pos[1]); out("work", pos[2]); out("ack", acks)
      out("by", fl["by"]); out("reason", fl["reason"])
    } else if (b == "work-approval") {
      out("cmd", a[1]); out("plan", a[2]); out("by", first("by")); out("token", first("fingerprint"))
    } else if (b == "lifecycle-lock") {
      out("cmd", a[1]); out("work", a[2]); out("token", first("expect"))
    } else {
      out("cmd", a[1]); if (substr(a[2], 1, 2) != "--") out("work", a[2])
      out("task", first("task", 1)); out("file", first("file", 1))
      out("by", first("by", 1)); out("reason", first("reason", 1))
    }
  }
  # a helper name in the text that isn't a clean word (a glob, $(…), a function) with anything dynamic
  if (named > nhelpers() && (dyn || xg)) unsure = 1
  if (unsure) print "unsure\t1"
  print "calls\t" calls
}
