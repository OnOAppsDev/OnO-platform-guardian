#!/usr/bin/env bash
# PreToolUse hook (Write | Edit | NotebookEdit | Skill | SlashCommand | Agent | Task): no file
# writes on main / master; on the project's central branch (develop, …) file writes go through with
# a warning, once per session and repo (0.8.3: a local debug loop — add logs, run, remove them —
# needs no branch, and the commit guard already keeps those changes off the branch). Claude never
# starts the Ono Project Inspector on a protected branch (it writes
# files, partly through helper scripts no write hook sees — the inspect gate stops the employee's
# typed command; this stops Claude starting it through a tool). Read-only inspect-status is fine.
# Protected = main, master, and the project's central branch when it's certain
# (scripts/protected-branch.sh). Guardian's own rule — it doesn't rely on any Ono plugin's hook
# (the dev plugin guards main/master on its own, on purpose; both stay).
#
# Only files inside a git repository that git would track: files outside any repo (Claude's
# memory, scratch, /tmp), anything under ~/.claude, and git-ignored files are never blocked.
# The Ono QA plugins own their git flow (the employee reviews and commits in the QA repo), so
# Guardian doesn't block them: the ono-plugin-qa QA repo (named in the workspace's
# .claude/qa-workspace.json, or its auto-detect: a *qa* repo next to the code repo) and the qa/
# folder next to matrix-qa.config.json.
# Writes through Bash aren't seen here; the commit guard (pre-tool-use.sh) denies commit / push
# on a protected branch, and server-side branch protection is the real guarantee.
# Fails open: anything unexpected → exit 0, no output. Never writes stderr.
#
# Env: PG_WRITE_GUARD=off disables it.

[ "${PG_WRITE_GUARD:-}" = "off" ] && exit 0
exec 2>/dev/null
command -v git >/dev/null || exit 0
here="$(cd "$(dirname "$0")" && pwd)"
scripts="${CLAUDE_PLUGIN_ROOT:-$here/..}/scripts"
payload="$(cat)"

# one awk pass (process launches are the cost — this runs before every write): the first
# string value of each key, unescaped, one per line: tool_name, file_path, notebook_path, cwd,
# and what a Skill / SlashCommand / Agent / Task call starts
fields="$(printf '%s' "$payload" | awk '
  { buf = buf $0 "\n" }
  function val(key,   i, s, out, c, n) {
    i = index(buf, "\"" key "\""); if (!i) return ""
    s = substr(buf, i + length(key) + 2); if (!match(s, /^[ \t\r\n]*:[ \t\r\n]*"/)) return ""
    s = substr(s, RLENGTH + 1, 4096); out = ""   # values are short; never walk a big file body
    while (length(s) > 0) {
      c = substr(s, 1, 1)
      if (c == "\\") { n = substr(s, 2, 1)
        if (n == "n" || n == "t") out = out " "; else out = out n
        s = substr(s, 3); continue }
      if (c == "\"") break
      out = out c; s = substr(s, 2)
    }
    return out
  }
  END { printf "%s\n%s\n%s\n%s\n%s %s %s\n%s\n", val("tool_name"), val("file_path"), val("notebook_path"),
          val("cwd"), val("skill"), val("command"), val("subagent_type"), val("session_id") }')"
{ IFS= read -r tool; IFS= read -r file; IFS= read -r nb; IFS= read -r cwd; IFS= read -r starts; IFS= read -r session; } <<EOF
$fields
EOF

json_esc() {
  printf '%s' "$1" | tr -d '\000-\011\013-\037' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' \
    | awk '{ printf "%s%s", (NR > 1 ? "\\n" : ""), $0 }'
}
deny() {
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$(json_esc "$1")"
  exit 0
}
# ask REASON → the employee's own click; where no prompt can show (bypass / dontAsk) → deny
ask() {
  case "$(printf '%s' "$payload" | sed -n 's/.*"permission_mode"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)" in
    bypassPermissions|dontAsk) deny "$1
This permission mode shows no confirmation prompt, so it was refused — nothing was written. Switch to the default or auto mode (Shift+Tab) if the employee wants it." ;;
  esac
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"%s"}}\n' "$(json_esc "$1")"
  exit 0
}
# Windows: Claude Code sends native paths (C:\repo\a.ts, C:/repo/a.ts, \\?\C:\…). Read as relative,
# they were joined onto the session folder, and with the session outside the repo the write on a
# protected branch went through (the dev plugin had the same bug until 0.9.2). Git Bash's own
# form is /c/repo/a.ts. PG_WIN_ROOT (tests only) puts the drive letters under a test folder.
winpath() {   # → $WP; plain bash, no process: on Windows the session folder makes this run on every write
  local p="$1" d i up=ABCDEFGHIJKLMNOPQRSTUVWXYZ lo=abcdefghijklmnopqrstuvwxyz
  case "$p" in '\\?\'[A-Za-z]:[\\/]*|'//?/'[A-Za-z]:[\\/]*) p="${p#????}" ;; esac
  case "$p" in
    [A-Za-z]:[\\/]*) d="${p%%:*}"; i="${up%%"$d"*}"; [ "${#i}" -lt 26 ] && d="${lo:${#i}:1}"
                     p="${p#?:}"; WP="${PG_WIN_ROOT:-}/$d${p//\\//}" ;;
    *) WP="$p" ;;
  esac
}
case "$file$nb$cwd" in *[A-Za-z]:[\\/]*)
  winpath "$file"; file="$WP"; winpath "$nb"; nb="$WP"; winpath "$cwd"; cwd="$WP" ;; esac
[ -d "$cwd" ] || cwd="${CLAUDE_PROJECT_DIR:-$PWD}"

case "$tool" in
  Write|Edit|MultiEdit) ;;
  NotebookEdit) [ -n "$nb" ] && file="$nb" ;;
  Skill|SlashCommand|Agent|Task)
    case "$starts" in *ono-project-inspector*) ;; *) exit 0 ;; esac
    case "$starts" in *inspect-status*) exit 0 ;; esac
    line="$("$scripts/protected-branch.sh" check "$cwd")"
    [ "${line%%	*}" = protected ] || exit 0
    rest="${line#*	}"; branch="${rest%%	*}"
    deny "[platform-guardian] Blocked: the Ono Project Inspector writes files, so it never runs on \`$branch\` (a protected branch).
Tell the employee in one line, then offer to create a work branch first: ask for a short name (suggest chore/project-inspection) and, once they confirm, run \`git switch -c <name>\`. Then start the inspector again." ;;
  *) exit 0 ;;
esac
[ -n "$file" ] || exit 0
case "$file" in /*) ;; *) file="$cwd/$file" ;; esac
case "$file" in "$HOME"/.claude/*) exit 0 ;; esac   # Claude's own memory, plans, settings

# protected_change plan|jira → "changed" when this Write / Edit / MultiEdit, applied to the real file
# (Edit / MultiEdit: each old_string → new_string, once and everywhere; both must keep it) changes the
# protected part: plan = a Bug Work Plan's approval lines, jira = .platform-guardian.json's "jira" value
protected_change() {
  printf '%s' "$payload" | awk -v tool="$tool" -v path="$file" -v mode="$1" '
      function prot(t) { return mode == "jira" ? jira(t) : planlines(t) }
      # every top-level "jira" member (JSON.parse decodes \uXXXX in key names and keeps the last
      # duplicate — all are kept here, so any of them changing counts), whitespace outside strings
      # dropped; "" when there is none. Text that is not balanced JSON → the whole text.
      function hexv(h,   i, v) { v = 0; for (i = 1; i <= 4; i++) v = v * 16 + index("0123456789abcdef", tolower(substr(h, i, 1))) - 1; return v }
      function jira(t,   i, L, c, nx, depth, instr, str, last, lastd, pend, cap, capd, out, vals, v) {
        L = length(t); depth = 0; instr = 0; pend = 0; cap = 0; vals = ""
        for (i = 1; i <= L; i++) {
          c = substr(t, i, 1)
          if (instr) {
            if (cap) out = out c
            if (c == "\\") { nx = substr(t, i + 1, 1); if (cap) out = out nx
              if (nx == "u") { v = hexv(substr(t, i + 2, 4)); str = str (v >= 32 && v < 127 ? sprintf("%c", v) : "?"); if (cap) out = out substr(t, i + 2, 4); i += 5 }
              else { str = str (nx == "n" ? "\n" : nx == "t" ? "\t" : nx); i++ }
              continue }
            if (c == "\"") { instr = 0; last = str; lastd = depth; pend = 1; continue }
            str = str c; continue
          }
          if (c ~ /[ \t\r\n]/) continue
          if (c == "\"") { instr = 1; str = ""; if (cap) out = out c; continue }
          if (c == ":" && pend && !cap && lastd == 1 && last == "jira") { pend = 0; cap = 1; capd = depth; out = ""; continue }
          pend = 0
          if (c == "{" || c == "[") { depth++; if (cap) out = out c; continue }
          if (c == "}" || c == "]") { depth--; if (cap && depth < capd) { cap = 0; vals = vals "|" out } else if (cap) out = out c; continue }
          if (c == "," && cap && depth == capd) { cap = 0; vals = vals "|" out; continue }
          if (cap) out = out c
        }
        if (instr || depth != 0 || cap) return (t ~ /[^ \t\r\n]/ ? "?" t : "")
        return vals
      }
      function planlines(t,   n, i, a, out, l) {
        n = split(t, a, "\n"); out = ""
        for (i = 1; i <= n; i++) { l = a[i]; sub(/\r$/, "", l); sub(/[ \t]+$/, "", l)
          if (l ~ /^(status|approved_[A-Za-z_]*|lifecycle_record)[ \t]*:/ || l ~ /^\*\*(Replan decided by|History integrity):\*\*/) out = out l "\n" }
        return out
      }
      function repl(t, o, nw, all,   i, out) {
        if (o == "") return t
        out = ""
        while ((i = index(t, o)) > 0) { out = out substr(t, 1, i - 1) nw; t = substr(t, i + length(o)); if (!all) break }
        return out t
      }
      { buf = buf $0 "\n" }
      END {
        s = buf; ne = 0; content = ""; hascontent = 0
        while (match(s, /"[A-Za-z_]+"[ \t\r\n]*:[ \t\r\n]*"/)) {
          k = substr(s, RSTART + 1, RLENGTH); sub(/".*/, "", k)
          s = substr(s, RSTART + RLENGTH); v = ""
          while (length(s) > 0) {
            c = substr(s, 1, 1)
            if (c == "\\") { e = substr(s, 2, 1)
              if (e == "n") v = v "\n"; else if (e == "t") v = v "\t"; else if (e == "r") v = v "\r"
              else if (e == "u") { v = v "?"; s = substr(s, 5) } else v = v e
              s = substr(s, 3); continue }
            if (c == "\"") { s = substr(s, 2); break }
            v = v c; s = substr(s, 2)
          }
          gsub(/\r/, "", v)   # CRLF files: compare and apply edits on LF text
          if (k == "old_string") { ne++; olds[ne] = v } else if (k == "new_string") news[ne] = v
          else if (k == "content") { content = v; hascontent = 1 }
        }
        cur = ""; exists = 0
        while ((getline l < path) > 0) { sub(/\r$/, "", l); cur = cur l "\n"; exists = 1 }
        before = prot(cur)
        if (tool == "Write") {
          after = prot(content)
          if (!exists) { n = split(after, a, "\n"); ok = 1
            for (i = 1; i <= n; i++) if (a[i] != "" && a[i] !~ /^status[ \t]*:[ \t]*draft$/) ok = 0
            print (ok ? "same" : "changed"); exit }
          print (before == after ? "same" : "changed"); exit
        }
        one = cur; all = cur
        for (i = 1; i <= ne; i++) { one = repl(one, olds[i], news[i], 0); all = repl(all, olds[i], news[i], 1) }
        print ((prot(one) == before && prot(all) == before) ? "same" : "changed")
      }'
}

# dev plugin 0.9.5 (guardian-integration.md § 11 B): a bug's lifecycle record and approval snapshots
# are written only by the plugin's helpers, and a Bug Work Plan's approval fields only by
# work-approval.ts / bug-transition.ts — on every branch. Claude writes a new plan (status: draft)
# and edits its body; it never adds, changes or removes these lines.
helper_only="[platform-guardian] Blocked: this is written only by the dev plugin's own helpers (Ono rule — the approval and lifecycle record must match what the employee approved)."
# the match ignores case (macOS / Windows disks do) and `..` / `.` segments (Windows paths are already
# converted above); only paths that mention bugs/ or ono-locks/ pay for it
lcfile=""
case "$file" in *[Bb][Uu][Gg][Ss]/*|*[Oo][Nn][Oo]-[Ll][Oo][Cc][Kk][Ss]/*)
  lcfile="$(printf '%s' "$file" | tr '[:upper:]' '[:lower:]' | sed -e ':a' -e 's#/\./#/#;ta' -e ':b' -e 's#/[^/]*/\.\./#/#;tb')" ;;
esac
case "$lcfile" in
  */docs/bugs/*/bug-disposition.json|*/docs/bugs/*/approvals/*|*/docs/bugs/*/unapproved/*|*/.git/ono-locks/*)
    deny "$helper_only
Don't write, fix or delete it. If a check failed or a record looks wrong, report the dev plugin's outcome to the employee and follow its route (\`/analyze-bug <key>\` shows the bug's state; a missing record is restored from git). Lifecycle decisions go through \`bug-transition.ts\` after the employee chooses them." ;;
  */docs/bugs/*/bug-work-plan.md)
    # the plan's protected lines before and after this change — the edit applied to the real file
    # (Edit / MultiEdit: each old_string → new_string, once and everywhere; both must keep them)
    verdict="$(protected_change plan)"
    [ "$verdict" = changed ] && deny "$helper_only
This edit adds, changes or removes the Bug Work Plan's \`status\`, \`approved_*\` or \`lifecycle_record\` field, or its \`**Replan decided by:**\` / \`**History integrity:**\` line. Leave those lines exactly as they are and edit only the plan's content. Approval is the employee's answer to the plugin's own question, recorded by \`work-approval.ts approve … --fingerprint\`; lifecycle changes by \`bug-transition.ts apply\`." ;;
esac
# dev plugin 0.9.9+: the Jira projects it may write to come from .platform-guardian.json "jira" — a team's
# decision, committed through PR review. 0.9.9 reads it from the working tree, so Claude adding or changing
# it on its own (e.g. after the tracker guard refused a project) would authorise the next write. 0.9.10
# reads it only from the reviewed commit origin serves; the ask stays (any dev version) so the employee
# sees the change before it goes into a PR, where it would authorise once merged → the employee's click.
case "${file##*/}" in   # any case: macOS / Windows disks ignore it
  .[Pp][Ll][Aa][Tt][Ff][Oo][Rr][Mm]-[Gg][Uu][Aa][Rr][Dd][Ii][Aa][Nn].[Jj][Ss][Oo][Nn])
    if [ "$(protected_change jira)" = changed ]; then
      # on main / master the branch rule below denies every write — never weakened to an ask
      jd="${file%/*}"; [ -n "$jd" ] || jd=/
      while [ ! -d "$jd" ] && [ "$jd" != "/" ]; do jd="${jd%/*}"; [ -n "$jd" ] || jd=/; done
      jl="$("$scripts/protected-branch.sh" check "$jd")"; jb="${jl#*	}"; jb="${jb%%	*}"
      case "${jl%%	*}:$jb" in
        protected:[Mm][Aa][Ii][Nn]|protected:[Mm][Aa][Ss][Tt][Ee][Rr]) ;;
        *) ask "[platform-guardian] This changes which Jira projects the dev plugin may write to from this repository (\`.platform-guardian.json\` → \`jira\`). That is your team's decision, normally made in a reviewed PR. Approve only if you asked for exactly this change." ;;
      esac
    fi ;;
esac

# the nearest existing folder of the file → its repository (the file may not exist yet)
d="${file%/*}"; [ -n "$d" ] || d=/
while [ ! -d "$d" ] && [ "$d" != "/" ]; do d="${d%/*}"; [ -n "$d" ] || d=/; done

line="$("$scripts/protected-branch.sh" check "$d")"
[ "${line%%	*}" = protected ] || exit 0        # the common case: a work branch, or no repo
git -C "$d" check-ignore -q -- "$file" && exit 0   # ignored files can't reach the branch
rest="${line#*	}"; branch="${rest%%	*}"

# the Ono QA plugins' own repos / folders (see the header) — rare path, only on a protected branch,
# and only while that QA plugin is installed and on (0.8.0: the developer setup has no QA plugin,
# so a developer's "…qa…" repo on main is protected like any other)
top="$(git -C "$d" rev-parse --show-toplevel)"
dp="$(cd "$d" && pwd -P)"; real="$dp${file#"$d"}"        # the file, with the repo's spelling
parent="${top%/*}"; name="${top##*/}"
if ! "$scripts/ono-plugin.sh" active ono-plugin-qa; then :
elif [ -f "$parent/.claude/qa-workspace.json" ]; then
  grep -Eq "\"qaRepoPath\"[[:space:]]*:[[:space:]]*\"([^\"]*/)?$name/?\"" "$parent/.claude/qa-workspace.json" && exit 0
else
  case "$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')" in
    *qa*) for sib in "$parent"/*; do
            [ "$sib" != "$top" ] && [ -e "$sib/.git" ] && exit 0
          done ;;
  esac
fi
q="$(dirname "$real")"
"$scripts/ono-plugin.sh" active matrix-qa-plugin || q=""
while [ -n "$q" ]; do   # the qa/ folder next to the nearest matrix-qa.config.json
  [ -f "$q/matrix-qa.config.json" ] && { case "$real" in "$q"/qa/*) exit 0 ;; esac; break; }
  [ "$q" = "$top" ] || [ "$q" = / ] && break
  q="$(dirname "$q")"
done

case "$branch" in
  [Mm][Aa][Ii][Nn]|[Mm][Aa][Ss][Tt][Ee][Rr])
    deny "[platform-guardian] Blocked: \`$branch\` is a protected branch — no file changes here (Ono rule; work goes into a PR).
Tell the employee in one line, then offer to create a work branch: ask for a short name (follow the repo's naming, e.g. feature/…, bugfix/…) and, once they confirm, run \`git switch -c <name>\` — uncommitted changes move with it. Then redo this change. Never commit on \`$branch\`." ;;
esac

# the central branch (develop, …): the edit goes through. Warn once per session and repo — the
# employee may be debugging (temporary logs, a trial fix) and the commit guard denies commits here.
# the marker name: the session id (safe characters only) + a checksum of the repo path, so a long
# path can't pass the file-name limit and two repos never share one
session="${session//[^A-Za-z0-9-]/}"
mark="${PG_LOG_DIR:-$HOME/.claude/platform-guardian}/.state/warned-central-${session:-nosession}-$(printf '%s' "$top" | cksum | cut -d' ' -f1)"
[ -f "$mark" ] && exit 0
mkdir -p "${mark%/*}" && : >"$mark"
printf '{"systemMessage":"%s","hookSpecificOutput":{"hookEventName":"PreToolUse","additionalContext":"%s"}}\n' \
  "$(json_esc "⚠️ [platform-guardian] You're editing on \`$branch\`, the central branch. Fine for a local test (logs, a trial fix); commits and pushes here are blocked — move to a work branch to keep the change.")" \
  "$(json_esc "[platform-guardian] This edit is on \`$branch\`, the project's central branch. It is allowed as a local, uncommitted change (e.g. debug logs or a trial fix the employee asked for); a commit or push on \`$branch\` will be denied. Do what the employee asked. Don't repeat this warning. When they want to keep the change (or start a planned bug / feature flow), offer a work branch: \`git switch -c <name>\` — uncommitted changes move with it.")"
find "${mark%/*}" -name 'warned-central-*' -mtime +7 -delete   # old sessions; rare path only
exit 0
