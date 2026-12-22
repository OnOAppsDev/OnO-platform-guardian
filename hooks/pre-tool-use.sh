#!/usr/bin/env bash
# PreToolUse hook (Bash): commit-hygiene guard (G3.5).
#
# When a Bash command runs `git add` / `git stage` / `git commit`, works out
# which NEW files (not yet tracked) it would put into git — `git add --dry-run`
# with the same arguments, plus new files already staged for a commit — and
# checks them against routing/committed-artifacts.json and the project's
# .platform-guardian.json "commitPaths":
#   - on a `neverCommit` list (secrets, plugin scratch)        → deny, always
#   - a document / data / working file (.md .json .yaml .txt .log .html …),
#     or a file an Ono plugin writes (plugin `commit` lists)  → deny: it stays OUT of
#     the commit unless the employee asked for it in chat (the command then
#     carries PG_INCLUDE_FILES=1) or the project lists it in "commitPaths"
#   - the inspector's outputs, and the dev plugin's planning / review documents its PR-readiness
#     check requires (`requiredInPr`, frontmatter planning docs — 0.8.0)  → no output (committed)
#   - anything else (new source code, README / CHANGELOG, known config files) → no output
# On top of that, the EMPLOYEE confirms in a permission prompt ("ask"), never Claude alone:
#   - every `git commit` and `git push` — no commit or push without the employee's explicit OK;
#   - every PG_INCLUDE_FILES=1 add of non-code files — the flag alone no longer lets them in.
# Protected branches (scripts/protected-branch.sh: main, master, the project's central branch when
# certain): a `git commit` on one, or a `git push` whose target is one → deny, before anything else.
# A commit / push Guardian can't fully read (inside bash -c, sh -c, eval) while on one → deny too (0.8.3).
# Dev plugin 0.9.5 (its docs/guardian-integration.md § 11), on top:
#   - a state-changing lifecycle / approval helper (bug-transition.ts apply, work-approval.ts approve,
#     edit-approval.ts approve|expand, qa-handoff-gate.ts approve, lifecycle-lock.ts recover) → "ask":
#     the employee confirms the exact call (operation, --by, --reason) in a permission prompt — only a
#     human answers it, also in auto mode (a hook's "ask" goes to the prompt there, not to the
#     classifier — 0.9.3). In a mode where Claude Code shows no prompt (bypassPermissions, dontAsk,
#     unknown — hook input permission_mode) → deny: no click, no decision. Stop operations are never asked.
#     The prompt names what the call decides, read by scripts/helper-call.awk the way the helper
#     reads its arguments; two decisions in one command → deny (0.9.1).
#   - removing / overwriting a bug's lifecycle record, approval snapshots or lifecycle locks through
#     Bash (rm, mv, sed -i, > …) → deny; they are the plugin helpers' alone.
#   - a `git commit` in a repo with bug lifecycle records (docs/bugs/*/bug-disposition.json, or a plan
#     with lifecycle_record) → the plugin's `pr-readiness.ts --boundary staged` first: blockers
#     (CLOSED_WORK_STAGED, BUG_DISPOSITION_*, …), an older plugin that doesn't answer the commit
#     question, or no answer at all → deny (fail closed). A commit that stages on its own (-a, paths,
#     `git add … && git commit`) → deny: stage first, then commit alone, so the check sees the index.
#     Repos without lifecycle records never run it (nothing to enforce, no delay). The check has its
#     own deadline (PG_COMMIT_CHECK_BUDGET, 50 s from the hook's start; hooks.json allows 60): out of
#     time → deny, never an unchecked commit (0.9.1).
# Fails open: anything it can't parse → no output, exit 0 (the lifecycle checks above fail closed).
# Never writes stderr.
#
# Dev plugin 0.9.7 (0.9.4 here):
#   - a decision helper call Guardian reads exactly is left to the dev plugin's own confirm-decision-calls
#     hook (one prompt, its text) — only when the session loaded that plugin version and its guard, asked
#     about this exact call, answers ask / deny; Guardian's denies (no-prompt modes, two decisions) stay.
#   - a configured push refspec (remote.<name>.push) counts as a push target (protected-branch check).
#   - the commit / push the employee's ready decision authorised in advance (the dev plugin's own guard
#     says so, asked on the same payload) → no second prompt; every deny here still applies first.
#   - merging a PR (gh / glab / the REST merge endpoints), publishing a release, creating a gh alias
#     → ask every time (deny where no prompt shows): no plugin approval covers them.
#
# Env: PG_COMMIT_GUARD=off disables it; PG_ALLOWLIST overrides the allowlist path;
# PG_DELIVERY_BUDGET caps the delivery check (seconds, at most 25 — tests).

[ "${PG_COMMIT_GUARD:-}" = "off" ] && exit 0
exec 2>/dev/null

payload="$(cat)"
case "$payload" in
  *[Gg][Ii][Tt]*|*[Bb][Uu][Gg]*|*[Aa][Pp][Pp][Rr][Oo][Vv]*|*[Ll][Oo][Cc][Kk]*|*[Mm][Ee][Rr][Gg][Ee]*|*[Rr][Ee][Ll][Ee][Aa][Ss][Ee]*|*[Aa][Ll][Ii][Aa][Ss]*) ;;
  *) exit 0 ;;
esac
command -v git >/dev/null || exit 0

here="$(cd "$(dirname "$0")" && pwd)"
allowlist="${PG_ALLOWLIST:-${CLAUDE_PLUGIN_ROOT:-$here/..}/routing/committed-artifacts.json}"
[ -f "$allowlist" ] || exit 0

nl='
'
t0=$SECONDS # the hook's own clock (SECONDS can come in from the environment)
kids() { # PID → its child PIDs; `ps -ef` (UID PID PPID …, also Git Bash) where there is no pgrep
  if command -v pgrep >/dev/null 2>&1; then pgrep -P "$1" 2>/dev/null
  else ps -ef 2>/dev/null | awk -v p="$1" '$3 == p { print $2 }'; fi
}
tree() { # PID → it and all its descendants (the plugin's node runs two levels down)
  local c
  for c in $(kids "$1"); do tree "$c"; done
  echo "$1"
}
kill_tree() { kill -TERM $(tree "$1") 2>/dev/null; }

# json_str KEY [ANCHOR] → unescaped value of the first "KEY":"…" (after ANCHOR, if given).
json_str() {
  printf '%s' "$payload" | awk -v key="$1" -v anchor="${2:-}" '
    { s = s $0 "\n" }
    END {
      if (anchor != "") { i = index(s, "\"" anchor "\""); if (!i) exit; s = substr(s, i) }
      if (!match(s, "\"" key "\"[ \t\r\n]*:[ \t\r\n]*\"")) exit
      s = substr(s, RSTART + RLENGTH); out = ""
      for (j = 1; j <= length(s); j++) {
        c = substr(s, j, 1)
        if (c == "\\") {
          j++; e = substr(s, j, 1)
          if (e == "n") out = out "\n"; else if (e == "t") out = out "\t"
          else if (e == "u") { out = out "?"; j += 4 } else if (e != "r") out = out e
          continue
        }
        if (c == "\"") break
        out = out c
      }
      printf "%s", out
    }'
}

cmd="$(json_str command tool_input)"
dir="$(json_str cwd)"
[ -d "$dir" ] || dir="${CLAUDE_PROJECT_DIR:-$PWD}"

json_esc() {
  printf '%s' "$1" | tr -d '\000-\011\013-\037' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' \
    | awk '{ printf "%s%s", (NR > 1 ? "\\n" : ""), $0 }'
}
emit() { # emit DECISION REASON
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"%s","permissionDecisionReason":"%s"}}\n' \
    "$1" "$(json_esc "$2")"
}

# --- dev plugin 0.9.7: its own one-confirmation hook -----------------------------------------------
# dev_confirms → exit 0 when the dev plugin active for this project ships hooks/confirm-decision-calls
# (0.9.7+), registers it, and is the one this session loaded (session-start.sh records its installPath
# per session: an update installed mid-session isn't running yet). $dev_root is then its installPath.
# Turned off, missing, older, or not what the session loaded → exit 1: Guardian asks on its own.
dev_root=""
dev_confirms() {
  [ -n "$dev_root" ] && return 0
  local p sid rec
  p="$("$here/../scripts/dev-plugin.sh" path 2>/dev/null)" || return 1
  [ -f "$p/hooks/confirm-decision-calls.sh" ] && [ -f "$p/hooks/lib/decision-call-guard.mjs" ] || return 1
  grep -q 'confirm-decision-calls' "$p/.claude-plugin/plugin.json" 2>/dev/null || return 1
  "$here/../scripts/ono-plugin.sh" active ono-mobile-dev-plugin >/dev/null 2>&1 || return 1
  sid="$(printf '%s' "$(json_str session_id)" | tr -c 'A-Za-z0-9._-' '_')"
  [ -n "$sid" ] || return 1
  rec="$(cat "${PG_LOG_DIR:-$HOME/.claude/platform-guardian}/.state/dev-root-$sid" 2>/dev/null)"
  [ "$rec" = "$p" ] || return 1
  dev_root="$p"
}
# dev_guard → exit 0 with $dev_out = the dev plugin's OWN guard decision (hooks/lib/decision-call-guard.mjs)
# for this same payload, answered within what is left of the hook's time (at most 25 s); exit 1 when it
# couldn't be asked, was late or gave no JSON. Asked once per hook run.
dev_out=""; dev_asked=""
dev_guard() {
  [ -n "$dev_asked" ] && { [ -n "$dev_out" ]; return; }
  dev_asked=1
  dev_confirms || return 1
  local left tmp pid dog out cap=${PG_DELIVERY_BUDGET:-25}
  case "$cap" in ''|*[!0-9]*) cap=25 ;; esac
  cap=$((10#$cap)); [ "$cap" -le 25 ] || cap=25
  left=$(( 55 - (SECONDS - t0) )); [ "$left" -le "$cap" ] || left=$cap
  [ "$left" -ge 3 ] || return 1
  tmp="$(mktemp "${TMPDIR:-/tmp}/pg-devguard.XXXXXX" 2>/dev/null)" || return 1
  ( printf '%s' "$payload" | CLAUDE_PLUGIN_ROOT="$dev_root" "${PG_NODE:-node}" "$dev_root/hooks/lib/decision-call-guard.mjs" hook "$dev_root" ) >"$tmp" 2>/dev/null &
  pid=$!
  ( sleep "$left"; : >"$tmp.late"; t="$(tree "$pid")"; kill -TERM $t; sleep 1; kill -KILL $t ) >/dev/null 2>&1 &
  dog=$!
  wait "$pid" 2>/dev/null
  [ -f "$tmp.late" ] || kill_tree "$dog"
  wait "$dog" 2>/dev/null
  out="$(cat "$tmp")"; rm -f "$tmp"
  [ -f "$tmp.late" ] && { rm -f "$tmp.late"; return 1; }
  case "$out" in '{'*) dev_out="$out"; return 0 ;; esac
  return 1
}
# dev_asks → exit 0 when the dev plugin's guard itself asks or denies this exact call: only then does
# its prompt (or refusal) cover it, so Guardian may leave the decision to it (a spelling its guard
# misses — e.g. Work-Approval.ts on a case-insensitive disk — gets Guardian's prompt as before).
# Its ask covers the decision only when it is about the decision: its reason starts with its own
# "ONO DECISION —" summary (0.9.7, 0.9.8). Dev 0.9.8 checks merges first and asks with only the merge
# text, also for a merge that is just mentioned (0.9.5, found in review) — that is no decision prompt.
dev_asks() {
  dev_guard || return 1
  case "$dev_out" in
    *'"permissionDecision":"deny"'*|*'"permissionDecision":"ask","permissionDecisionReason":"ONO DECISION'*) return 0 ;;
  esac
  return 1
}
# dev_asks_other → exit 0 when the dev plugin's guard asks about this command, but not about its decision.
# A future guard that formats its answer differently matches no decision ask → every decision is
# refused here: fails closed and loudly (integration test), never a silent decision.
other_ask_msg="[platform-guardian] Blocked: this command holds a dev plugin decision, and the dev plugin's prompt for it is about something else (a merge, a release, an alias or other code — even one only mentioned in the command). One click must name the decision it records.
Run the decision as its own plain command, with nothing else in it or in its arguments, then anything else separately."
dev_asks_other() {
  dev_guard || return 1
  dev_asks && return 1
  case "$dev_out" in *'"permissionDecision":"ask"'*) return 0 ;; esac
  return 1
}
# delivery_authorised → exit 0 when the dev plugin's guard says this exact command is the delivery the
# employee authorised in advance (its ready decision is recorded and current: one `git add -- <paths>` /
# `git commit -m` / `git push [-u] origin <work branch>` / `gh pr create --draft`). Never with a
# configured push refspec (`remote.<name>.push`): git may send the branch somewhere else than its
# name says. No answer, late, or anything else → exit 1: Guardian asks as before (fails toward the
# prompt, never toward an unasked commit).
delivery_authorised() {
  [ -z "$(git -C "$dir" config --get-regexp '^remote\..*\.push$' 2>/dev/null)" ] || return 1
  dev_guard || return 1
  case "$dev_out" in
    *'"permissionDecision":"allow"'*'"permissionDecisionReason":"Delivery authorised in advance'*) return 0 ;;
  esac
  return 1
}

# --- dev plugin 0.9.5: lifecycle records and human decisions (before the git-only parsing) ----------
# lifecycle_repo TOPLEVEL → exit 0 when the dev plugin tracks bug lifecycles there
lifecycle_repo() {
  [ -n "$(git -C "$1" ls-files --cached --others --exclude-standard -- '*bug-disposition.json' | head -n 1)" ] && return 0
  git -C "$1" grep -q --untracked -e '^lifecycle_record:' -- '*bug-work-plan.md'
}
# one line per command, case folded (macOS / Windows disks ignore case): `\` + newline joined
flat="$(printf '%s\n' "$cmd" | awk '{ if (sub(/\\$/, "")) printf "%s ", $0; else print }' | tr '[:upper:]' '[:lower:]')"
has() { printf '%s\n' "$flat" | grep -Eq "$1"; }
deny_record() {
  emit deny "[platform-guardian] Blocked: this would remove, unstage or rewrite a bug's lifecycle record, approval snapshot, lifecycle lock or Bug Work Plan through the shell — only the dev plugin's helpers write those, and Claude edits a plan only with the Edit / Write tools (Ono rule).
Don't work around it. Report the dev plugin's outcome to the employee and follow its route: \`/analyze-bug <key>\` shows the bug's state; a missing record is restored from git (\`git restore <path>\`); a bug is closed with the plugin's own lifecycle decision, never by deleting its folder; a lock is recovered only with \`lifecycle-lock.ts recover\` after the employee decides. If the employee really wants it, they run the command themselves."
  exit 0
}
w='[^;&|]*'   # the rest of one shell segment
rec='(docs/bugs/[^[:space:];&|]*(bug-disposition\.json|/approvals|/unapproved)|ono-locks)'
plan='docs/bugs/[^[:space:];&|]*bug-work-plan\.md'
has "(^|[^[:alnum:]_.-])(rm|mv|cp|install|unlink|shred|truncate|ln)[[:space:]]$w$rec|(sed|perl)[[:space:]]+(-[a-z]*i|--in-place)$w($rec|$plan)|>[[:space:]]*[^;&|[:space:]]*($rec|$plan)|tee[[:space:]]$w($rec|$plan)|find[[:space:]]$w(docs/bugs|ono-locks)$w(-delete|-exec[[:space:]]+rm)" && deny_record
# a whole bug folder (or docs/bugs) removed or moved, where bugs have lifecycle records
if has "(^|[^[:alnum:]_.-])(rm|mv)[[:space:]]${w}docs/bugs(/[^/[:space:];&|]+)?/?([[:space:];&|]|\$)"; then
  t="$(git -C "$dir" rev-parse --show-toplevel)" && lifecycle_repo "$t" && deny_record
fi
# state-changing helpers: the employee's own click, on the exact call. The subcommand is the first
# argument after the script (the plugin's documented form); variables, globs and xargs can't be read.
helper=""
describe() { # helper script name → what the employee is asked to decide
  case "$1" in
    bug-transition) helper="apply a bug lifecycle decision (bug-transition.ts apply)" ;;
    work-approval) helper="record a plan approval (work-approval.ts approve)" ;;
    edit-approval) helper="record a code-edit approval for a fix cycle or task (edit-approval.ts approve / expand)" ;;
    qa-handoff-gate) helper="approve the QA handoff (qa-handoff-gate.ts approve)" ;;
    lifecycle-lock) helper="recover a bug's lifecycle lock (lifecycle-lock.ts recover)" ;;
  esac
}
dec='(bug-transition(\.ts)?["'"'"']?[[:space:]]+["'"'"']?apply|work-approval(\.ts)?["'"'"']?[[:space:]]+["'"'"']?approve|edit-approval(\.ts)?["'"'"']?[[:space:]]+["'"'"']?(approve|expand)|qa-handoff-gate(\.ts)?["'"'"']?[[:space:]]+["'"'"']?approve|lifecycle-lock(\.ts)?["'"'"']?[[:space:]]+["'"'"']?recover)(["'"'"']|[^[:alnum:]_-]|$)'
sc() { has "$1(\.ts)?[\"']?[[:space:]]+[\"']?($2)([\"']|[^[:alnum:]_-]|\$)"; }
if sc bug-transition apply; then describe bug-transition
elif sc work-approval approve; then describe work-approval
elif sc edit-approval 'approve|expand'; then describe edit-approval
elif sc qa-handoff-gate approve; then describe qa-handoff-gate
elif sc lifecycle-lock recover; then describe lifecycle-lock
fi
# Read the call the way the helper reads its own arguments (scripts/helper-call.awk): only the
# simple command that holds it, so --reason text or another command can't put words in the prompt.
# It also finds calls the pattern above misses (a flag before the subcommand, a'pply, ap\<newline>ply).
call=""; calls=0
if has '(bug-transition|work-approval|edit-approval|qa-handoff-gate|lifecycle-lock)'; then
  call="$(printf '%s' "$cmd" | awk -f "$here/../scripts/helper-call.awk" 2>/dev/null)"
  calls="$(printf '%s\n' "$call" | awk -F '\t' '$1 == "calls" { print $2 + 0; exit }')"
  [ -n "$helper" ] || [ "${calls:-0}" -lt 1 ] || describe "$(printf '%s\n' "$call" | awk -F '\t' '$1 == "script" { print $2; exit }')"
  # a helper whose subcommand Guardian can't see ($'apply', "$@", xargs, a glob in its name): treat
  # it as a decision — asked with the warning, denied where no prompt shows
  [ -n "$helper" ] || [ -z "$(printf '%s\n' "$call" | awk -F '\t' '$1 == "unsure"')" ] ||
    helper="run a dev plugin helper whose subcommand Guardian can't see (it may apply / approve / expand / recover)"
fi
helper_why=""
if [ -n "$helper" ]; then
  f() { printf '%s\n' "$call" | awk -F '\t' -v k="$1" '$1 == k { sub(/^[^\t]*\t/, ""); print; exit }'; }
  # decisions in the raw text too: one inside bash -c '…', eval or a here-doc is no word of its own
  raw="$(printf '%s\n' "$flat" | grep -Eo "$dec" | wc -l | tr -d ' ')"
  [ "${raw:-0}" -gt "${calls:-0}" ] && calls=$raw
  readable=""
  [ "${calls:-0}" -eq 1 ] && [ -z "$(f dynamic)" ] && [ -n "$(f script)" ] && readable=1
  # json_str drops \r and turns \b \f into letters; bash hands the helper the real characters
  printf '%s' "$payload" | grep -Eq '(^|[^\\])(\\\\)*\\([bfr]|u00[01])' && readable=""
  by=""; reason=""; work=""; detail=""; tok=""
  if [ -n "$readable" ]; then
    by="$(f by)"; reason="$(f reason)"; work="$(f work)"
    describe "$(f script)" # the call that was read, not the first pattern that matched
  fi
  if [ "${calls:-0}" -gt 1 ]; then
    emit deny "[platform-guardian] Blocked: one command holds ${calls} decisions (approve / apply / expand / recover), and one click would answer them all.
Each decision is the employee's, on its own. Run them one at a time, each as its own command."
    exit 0
  fi
  mode="$(json_str permission_mode)"
  # auto mode shows a hook's "ask" as a prompt; the classifier doesn't decide it (0.9.3)
  case "$mode" in
    ''|default|acceptEdits|plan|auto) ;;
    *) emit deny "[platform-guardian] Blocked: Claude wants to ${helper}${work:+ for $work}. That is the employee's decision, confirmed with their own click — and in \`$mode\` mode Claude Code shows no permission prompt.
Tell the employee in one line: switch to normal or auto mode (Shift+Tab) and answer the plugin's question again, or run the command themselves by typing it with \`!\` in front. Never retry it on your own."
       exit 0 ;;
  esac
  if [ -n "$readable" ]; then
    add() { [ -n "$2" ] && detail="$detail${detail:+ · }$1: $2"; return 0; }
    add transition "$(f transition)"; add "superseded by / transferred to" "$(f to)"
    add files "$(f files)"; add plan "$(f plan)"; add task "$(f task)"; add file "$(f file)"
    add boundary "$(f boundary)"; add trigger "$(f trigger)"; add "Major findings accepted" "$(f ack)"
    tok="$(f token)"
    case "$tok" in sha256:????????????*) tok="$(printf '%.19s' "$tok")…" ;; esac
  fi
  helper_why="
• ${helper}${work:+ for $work} — as \"${by:-?}\"${reason:+, reason: \"$reason\"}.${detail:+
  Exactly: $detail — check it matches what you just chose.}${tok:+
  Plugin check token: $tok (the plugin verifies it; nothing for you to compare).}"
  [ -n "$readable" ] || helper_why="$helper_why
  ⚠️ Guardian couldn't read this call exactly (built from variables, wrapped, or quoted oddly) — read the command below before you choose."
  helper_why="$helper_why
  Approve only if YOU just chose this exact option and that is your name. \"Continue\" or \"yes\" to something else is not this decision."
  # dev plugin 0.9.7+: its own confirm-decision-calls hook asks for this exact call, with what it
  # decides (incl. the delivery a plan or ready decision authorises). Claude Code shows one prompt
  # for both hooks, and which hook's text it shows isn't documented — so Guardian adds no second
  # text for a call it read exactly. Its denies above (no-prompt modes, two decisions) still apply.
  [ -n "$readable" ] && dev_asks && helper_why=""
  # the dev plugin asks about something else in this command (a merge or release, even one only
  # mentioned in an argument): Claude Code shows one prompt and its text may be that one, which never
  # names the decision. One click must name what it decides → refused, run the decision on its own.
  if dev_asks_other; then
    emit deny "$other_ask_msg"
    exit 0
  fi
fi

# --- merge and release: never covered by any plugin approval (0.9.4) --------------------------------
# Dev plugin 0.9.7 delivers on its own after the employee's ready decision: one commit, a push of the
# work branch, a draft PR — never a merge or a release. Merging a PR, publishing a release and
# creating a gh alias (which could hide either) are asked here, each time; where no prompt can show,
# denied. Read from the text (case folded, `\`-newlines joined), so wrappers (bash -c, eval, env,
# a path to gh) don't hide it. Not seen: a gh alias made earlier, a script file that merges.
merge_why=""
fl='(-[^[:space:]]+([[:space:]]+[^-[:space:]][^[:space:]]*)?[[:space:]]+)*'   # global flags, e.g. -R o/r
q="[\"']?"
# where a command starts: line start, after ; & | ( { ` $( , after a wrapper word (bash -c ', eval ",
# env, xargs, sudo …) or a VAR=value; an optional \ and a path in front of the program. A mention of
# "gh pr merge" in a grep pattern, an echo or a commit message isn't a command and isn't asked.
cp='(^|[;&|({`]|\$\(|(^|[[:space:]])(then|do|else|if|while|until|!|bash|sh|zsh|dash|eval|env|command|exec|xargs|sudo|time|nohup|watch)([[:space:]]+-[^[:space:]]+)*[[:space:]]+["'"'"']?|(^|[[:space:]])[a-z_][a-z0-9_]*=[^[:space:]]*[[:space:]]+)[[:space:]]*\\?(/[^[:space:];&|]*/)?'
# a request that writes (the merge and release endpoints are PUT / POST / PATCH / DELETE; a field or
# body makes gh api a POST); reading them (GET) isn't asked
apiw='(-x[[:space:]]*["'"'"']?(post|put|patch|delete)|--method[[:space:]=]*["'"'"']?(post|put|patch|delete)|[[:space:]]-f[[:space:]]|--(raw-)?field|--input)'
curlw='(-x[[:space:]]*["'"'"']?(post|put|patch|delete)|--request[[:space:]=]*["'"'"']?(post|put|patch|delete)|[[:space:]]-d|--data|--json)'
mp='(/pulls/[^[:space:]/]+/merge|/merges([^[:alnum:]_]|$)|pullrequests/[^[:space:]/]+/merge|merge_requests/[^[:space:]/]+/merge)'
api="${cp}(gh|glab)${q}[[:space:]]+(${w}[[:space:]])?api[[:space:]]"
if has "${cp}gh${q}[[:space:]]+${fl}${q}pr${q}[[:space:]]+${fl}${q}merge${q}([[:space:];&|)\"']|\$)" ||
   has "${cp}glab${q}[[:space:]]+${fl}${q}mr${q}[[:space:]]+${fl}${q}merge${q}([[:space:];&|)\"']|\$)" ||
   has "${api}$w(mergepullrequest|enablepullrequestautomerge)" ||
   has "${api}$w(${mp}$w${apiw}|${apiw}$w${mp})" ||
   has "${cp}(curl|wget|https?|xh)[[:space:]]$w(${mp}$w${curlw}|${curlw}$w${mp})"; then
  merge_why="
• Merge a pull request — a separate decision: no plan, ready or delivery approval covers it. Approve only if YOU asked for this merge now."
fi
if has "${cp}gh${q}[[:space:]]+${fl}${q}release${q}[[:space:]]+${fl}${q}(create|delete|edit|upload)${q}([[:space:];&|)\"']|\$)" ||
   has "${cp}glab${q}[[:space:]]+${fl}${q}release${q}[[:space:]]+${fl}${q}(create|delete|update|upload)${q}([[:space:];&|)\"']|\$)" ||
   has "${api}$w(/releases$w${apiw}|${apiw}$w/releases)" ||
   has "${cp}(curl|wget|https?|xh)[[:space:]]$w(/releases$w${curlw}|${curlw}$w/releases)"; then
  merge_why="$merge_why
• Publish or change a release — a separate decision: no plugin approval covers it. Approve only if YOU asked for this release now."
fi
if has "${cp}(gh|glab)${q}[[:space:]]+${fl}${q}alias${q}[[:space:]]+${fl}${q}(set|import)${q}([[:space:];&|)\"']|\$)"; then
  merge_why="$merge_why
• Create a command alias — it could later run a merge or a release that Guardian can't see. Approve only if YOU asked for this alias."
fi
# the dev plugin's decisions Guardian doesn't ask for itself (its own hook does) count here too
other_dec="(feature-questions(\\.ts)?${q}[[:space:]]$w(answer|accept|withdraw|reopen|clear-mandatory|import)|bug-verification(\\.ts)?${q}[[:space:]]${w}record)"
# …and get the same rule as Guardian's own: the plugin's prompt must be its decision summary
if has "$other_dec" && dev_asks_other; then
  emit deny "$other_ask_msg"
  exit 0
fi
# a decision and a merge / release / alias in one command: one click would answer both, and dev plugin
# 0.9.8's guard asks with only the merge text (its merge check runs first), so Guardian would stand
# down on a prompt that never names the decision (0.9.5, found in review). Same rule as two decisions.
if [ -n "$merge_why" ] && { [ -n "$helper" ] || has "$other_dec"; }; then
  emit deny "[platform-guardian] Blocked: one command holds a dev plugin decision and a merge, a release or a command alias, and one click would answer both.
Each is the employee's own decision. Run them one at a time, each as its own command."
  exit 0
fi
if [ -n "$merge_why" ]; then
  mode="$(json_str permission_mode)"
  case "$mode" in
    ''|default|acceptEdits|plan|auto) ;;
    *) emit deny "[platform-guardian] Blocked: a merge, a release or a command alias is the employee's own decision, confirmed with their own click — and in \`$mode\` mode Claude Code shows no permission prompt.
Tell the employee in one line: they can switch to normal or auto mode (Shift+Tab) and ask again, or run the command themselves with \`!\` in front. Never retry it on your own."
       exit 0 ;;
  esac
fi
case "$cmd" in *git*) ;; *)
  [ -n "$helper_why$merge_why" ] && emit ask "[platform-guardian] Claude wants to:$helper_why$merge_why
Nothing is decided for you. Not sure? Choose No and ask Claude why."
  exit 0 ;;
esac

# --- allowlist → lines "commit<TAB>glob" / "never<TAB>glob" / "except<TAB>glob" --------
rules="$(awk '
  /"(commit|requiredInPr|neverCommit|doNotTouch)"[ \t]*:[ \t]*\[/ {
    mode = ($0 ~ /"commit"/) ? "commit" : (($0 ~ /"requiredInPr"/) ? "required" : (($0 ~ /"neverCommit"/) ? "never" : "skip"))
    if ($0 ~ /\]/) mode = ""
    next
  }
  mode != "" && /\]/ { mode = ""; next }
  mode == "commit" || mode == "required" || mode == "never" {
    if (match($0, /"[^"]*"/)) {
      p = substr($0, RSTART + 1, RLENGTH - 2)
      if (mode == "never" && substr(p, 1, 1) == "!") print "except\t" substr(p, 2)
      else print mode "\t" p
    }
  }' "$allowlist")"
[ -n "$rules" ] || exit 0
[ -n "${PG_GUARD_DUMP_RULES:-}" ] && { printf '%s\n' "$rules"; exit 0; }   # tests only

# glob_match PATH GLOB — git-style: no "/" → basename at any depth; trailing "/" →
# that directory at any depth; `*` (and "**") also cross "/".
glob_match() {
  local path="$1" p="$2"
  case "$p" in
    */) p="${p%/}"; case "/$path/" in */"$p"/*) return 0 ;; esac; return 1 ;;
  esac
  case "$p" in
    */*) p="${p#/}"; case "$path" in $p) return 0 ;; esac ;;
    *) case "${path##*/}" in $p) return 0 ;; esac ;;
  esac
  return 1
}

rule_match() { # rule_match KIND PATH
  local kind glob
  while IFS="	" read -r kind glob; do
    [ "$kind" = "$1" ] && glob_match "$2" "$glob" && return 0
  done <<EOF
$rules
EOF
  return 1
}

# project_paths TOPLEVEL → the project's .platform-guardian.json "commitPaths" globs, one per line
# (read without jq: keep the array on one line).
project_paths() {
  [ -f "$1/.platform-guardian.json" ] || return 0
  sed -n 's/.*"commitPaths"[[:space:]]*:[[:space:]]*\[\([^]]*\)\].*/\1/p' "$1/.platform-guardian.json" \
    | head -n 1 | tr ',' '\n' | sed -n 's/^[[:space:]]*"\([^"]*\)"[[:space:]]*$/\1/p'
}

# classify PATH FILE TOPLEVEL (PATH repo-relative; FILE absolute) → never | stray | ok
classify() {
  local path="$1" file="$2" base="${1##*/}" g
  if ! rule_match except "$path" && rule_match never "$path"; then echo never; return; fi
  while IFS= read -r g; do
    [ -n "$g" ] && glob_match "$path" "$g" && { echo ok; return; }
  done <<PATHS
$(project_paths "$3")
PATHS
  case "$base" in
    README*|CHANGELOG*|LICENSE*|CONTRIBUTING*|CODEOWNERS|SECURITY*|.platform-guardian.json) echo ok; return ;;
    # config files a code change legitimately adds
    .env.example|package.json|package-lock.json|tsconfig*.json|jsconfig*.json|app.json|eas.json|babel.config.json|\
    .eslintrc*|.prettierrc*|Contents.json|pubspec.yaml|pnpm-workspace.yaml|\
    docker-compose*.yml|docker-compose*.yaml) echo ok; return ;;
  esac
  case "$path" in .github/*|.gitlab-ci.yml|.circleci/*) echo ok; return ;; esac
  # the Ono Project Inspector's outputs are mandatory project infrastructure (the inspect gate
  # reads them) — committed so the whole team shares one inspection
  case "$path" in AUDIT.md|CLAUDE.md|docs/project/*|audits/*|.ono/state.json|.ono/repo-knowledge.json) echo ok; return ;; esac
  # …also when the project lives in a subfolder (yestvos/YesTVOS/): <sub>/docs/project/x.md is an
  # inspector output if <sub> holds the inspector's AUDIT.md or .ono/state.json
  local sub=""
  case "$path" in
    */docs/project/*) sub="${path%%/docs/project/*}" ;;
    */audits/*)       sub="${path%%/audits/*}" ;;
    */.ono/state.json|*/.ono/repo-knowledge.json) sub="${path%/.ono/*}" ;;
    */AUDIT.md|*/CLAUDE.md) sub="${path%/*}" ;;
  esac
  if [ -n "$sub" ] && { [ -f "$3/$sub/.ono/state.json" ] ||
       { [ -f "$3/$sub/AUDIT.md" ] && head -5 "$3/$sub/AUDIT.md" | grep -q '^# AUDIT\.md'; }; }; then
    echo ok; return
  fi
  # the dev plugin's planning and review documents (0.8.0): its PR-readiness check blocks a PR
  # without them, so they go in with the code (its *.tmp atomic-write files match no rule here)
  rule_match required "$path" && { echo ok; return; }
  case "$base" in *.md) [ -f "$file" ] && head -n 25 "$file" | grep -q '^doc_schema_version:' &&
    head -n 25 "$file" | grep -q '^feature:' && { echo ok; return; } ;; esac
  rule_match commit "$path" && { echo stray; return; }
  case "$base" in
    *.md|*.markdown|*.txt|*.log|*.html|*.htm|*.csv|*.tsv|*.tmp|*.out|*.orig|*.rej|*.patch|*.diff|*.swp|\
    *.json|*.jsonl|*.yaml|*.yml) echo stray ;;
    *) echo ok ;;
  esac
}

# --- walk the command: `cd X`, `git [-C X] add|stage|commit …` -------------------------
new_files=""   # lines "<toplevel><TAB><repo-relative path>"
commits="" pushes=""   # branch per `git commit` / `git push` in the command
blocked=""             # "commit on X" / "push to X" where X is a protected branch
switched=""            # `git switch -c X` / `checkout -b X` earlier in the same command → later
                       # commits / pushes happen on X, not on today's branch
commit_tops=""         # repo of each `git commit` (0.9.5 commit boundary)
cli_alias=""           # `git -c alias.X=Y` in this command: "X<TAB>Y" lines
dir_unknown=""         # cd / pushd to a folder Guardian can't resolve, --git-dir, GIT_DIR=…
case "$cmd" in *GIT_DIR=*|*GIT_WORK_TREE=*) dir_unknown=1 ;; esac
self_staging=""        # the index changes inside this command (git add / rm / mv before the commit,
                       # commit -a / -i / -o / paths) → the staged check can't see the commit's content

add_new() { # add_new TOPLEVEL PATHS(newline-separated, repo-relative)
  local top="$1" tracked p
  [ -n "$2" ] || return
  tracked="$(printf '%s\n' "$2" | tr '\n' '\0' | xargs -0 git -C "$top" --literal-pathspecs ls-files --cached -- )"
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    case "$nl$tracked$nl" in *"$nl$p$nl"*) continue ;; esac
    new_files="$new_files$top	$p$nl"
  done <<EOF
$2
EOF
}

session_dir="$dir"   # where the session is — a commit Guardian can't place is judged here
segments="$(printf '%s\n' "$cmd" | awk '
  # a here-document body is data (a commit message), never a command: keep its opening line only
  doc != "" { t = $0; if (strip) sub(/^\t+/, "", t); if (t == doc) doc = ""; next }
  { line = $0
    if (match(line, /<<-?[ \t]*["\047]?[A-Za-z_][A-Za-z0-9_]*["\047]?/)) {
      d = substr(line, RSTART, RLENGTH); strip = (d ~ /^<<-/); gsub(/^<<-?[ \t]*["\047]?|["\047]$/, "", d); doc = d }
    if (sub(/\\$/, "", line)) printf "%s ", line; else print line }' | sed -e 's/&&/\
/g' -e 's/[;|]/\
/g')"

while IFS= read -r seg; do
  # leading VAR=value assignments (e.g. PG_INCLUDE_FILES=1 git add …) don't hide the git command
  # …nor do shell wrappers: ( { if/then/do/else, env, command; and a trailing ) or }
  seg="$(printf '%s' "$seg" | sed -E -e 's/^[[:space:]]+//' \
    -e 's/^(([({][[:space:]]*)|((if|then|do|else|env|command|exec|time)[[:space:]]+))*//' \
    -e 's/^([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*//' \
    -e 's/[[:space:]]*[)}]+[[:space:]]*$//' -e 's#^[^[:space:]]*/git([[:space:]]|$)#git\1#' -e 's/^pushd([[:space:]]|$)/cd\1/')"
  case "$seg" in
    cd|cd\ *|git|git\ *) ;;
    *) continue ;;
  esac
  tokens="$(printf '%s' "$seg" | xargs printf '%s\n')" || tokens=""
  # unbalanced quotes (e.g. a split commit message): still check what a commit would take
  [ -z "$tokens" ] && case "$seg" in git*commit*) tokens="git${nl}commit" ;; esac
  set --
  while IFS= read -r t; do set -- "$@" "$t"; done <<EOF
$tokens
EOF
  [ "$#" -gt 0 ] || continue

  if [ "$1" = cd ]; then
    # a folder Guardian can't resolve: later commits / pushes are judged as unreadable (0.9.0)
    case "${2:-}" in ''|*'$'*|*'`'*|'~'*) dir_unknown=1; continue ;; esac
    case "$2" in /*) d="$2" ;; *) d="$dir/$2" ;; esac
    [ -d "$d" ] && dir="$d"
    continue
  fi

  shift   # git
  gdir="$dir"
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -C) gdir="$(cd "$gdir" && cd "${2:-.}" && pwd)" || continue 2; shift 2 ;;
      -c) case "${2:-}" in alias.*=*) a="${2#alias.}"; cli_alias="$cli_alias${a%%=*}	${a#*=}$nl" ;; esac; shift 2 ;;
      --git-dir*|--work-tree*) dir_unknown=1; continue 2 ;;
      -*) shift ;;
      *) break ;;
    esac
  done
  [ "$#" -gt 0 ] || continue
  sub="$1"; shift
  top="$(git -C "$gdir" rev-parse --show-toplevel)" || continue
  # an alias (`git ci`, `-c alias.ci=commit`) is judged as what it runs, with its own arguments
  case "$sub" in add|stage|commit|push|switch|checkout|status|log|diff|show|fetch|pull|branch|restore|reset|rm|mv) ;;
    *) al="$(printf '%s' "$cli_alias" | awk -F'\t' -v k="$sub" '$1 == k { v = $2 } END { print v }')"
       [ -n "$al" ] || al="$(git -C "$top" config --get "alias.$sub")"
       case "$al" in
         ''|'!'*) ;;
         *) set -- $al "$@"; sub="$1"; shift ;;
       esac ;;
  esac
  case "$sub" in commit|push) [ -n "$dir_unknown" ] && { unparsed=1; continue; } ;; esac

  branch_now() { [ -n "$switched" ] && printf '%s' "$switched" ||
    git -C "$top" symbolic-ref --short -q HEAD 2>/dev/null || git -C "$top" rev-parse --abbrev-ref HEAD 2>/dev/null; }
  case "$sub" in
    switch|checkout)
      while [ "$#" -gt 0 ]; do
        case "$1" in
          -c|-C|-b|-B|--create|--force-create) [ -n "${2:-}" ] && switched="$2"; break ;;
          --create=*|--force-create=*) switched="${1#*=}"; break ;;
          -c?*|-C?*|-b?*|-B?*) switched="${1#-?}"; break ;;
          --detach|-d|--) break ;;
          -) switched="$(git -C "$top" rev-parse --abbrev-ref '@{-1}' 2>/dev/null)"; break ;;
          -*) ;;
          *) # the last argument and an existing local branch (`checkout <branch> -- <file>` is a file)
             [ "$#" -eq 1 ] && git -C "$top" show-ref --verify -q "refs/heads/$1" && switched="$1"; break ;;
        esac
        shift
      done
      ;;
    rm|mv|restore|reset|apply|checkout-index|update-index|read-tree) self_staging=1 ;;
    add|stage)
      self_staging=1
      case "$seg" in *'$'*|*'`'*) continue ;; esac
      # interactive modes would wait for input (and -i ignores --dry-run)
      for a in "$@"; do
        case "$a" in -p|--patch|-i|--interactive|-e|--edit) continue 2 ;; esac
      done
      paths="$(git -C "$gdir" -c core.quotepath=false add --dry-run "$@" \
               | sed -n "s/^add '\(.*\)'\$/\1/p")"
      add_new "$top" "$paths"
      ;;
    push)
      cur="$(branch_now)"
      pushes="$pushes$cur$nl"
      # targets: refspec destinations (src:dst, or a bare name), none given → the current branch
      remote="" targets="" skip="" every="" tags=""
      for a in "$@"; do
        [ -n "$skip" ] && { skip=""; continue; }
        case "$a" in
          --repo) remote="(repo)"; skip=1; continue ;;
          --repo=*) remote="(repo)"; continue ;;
          -o|--push-option|--receive-pack|--exec) skip=1; continue ;;
          --all|--mirror|--branches) every=1; continue ;;
          --tags) tags=1; continue ;;
          -*) continue ;;
        esac
        [ -z "$remote" ] && { remote="$a"; continue; }
        t="${a#+}"; t="${t##*:}"; t="${t#refs/}"; t="${t#heads/}"
        [ "$t" = HEAD ] || [ "$t" = @ ] || [ -z "$t" ] && t="$cur"
        targets="$targets$t$nl"
      done
      # --all / --mirror push every local branch; --tags alone pushes no branch
      [ -n "$every" ] && targets="$targets$(git -C "$top" for-each-ref --format='%(refname:short)' refs/heads)$nl"
      [ -n "$targets" ] || [ -n "$tags" ] || targets="$cur$nl"
      # a configured push refspec (remote.<name>.push, e.g. feature/x:main) sends a branch to another
      # name than the command shows: its destinations count as targets too (0.9.4)
      case "$remote" in ''|'(repo)') rn=origin ;; *) rn="$remote" ;; esac
      while IFS= read -r t; do
        [ -n "$t" ] || continue
        t="${t#+}"; t="${t##*:}"; t="${t#refs/}"; t="${t#heads/}"
        [ -n "$t" ] && targets="$targets$t$nl"
      done <<EOF
$(git -C "$top" config --get-all "remote.$rn.push" 2>/dev/null)
EOF
      while IFS= read -r t; do
        [ -n "$t" ] && "$here/../scripts/protected-branch.sh" is "$t" "$top" &&
          blocked="${blocked}push to $t$nl"
      done <<EOF
$targets
EOF
      ;;
    commit)
      cur="$(branch_now)"
      commits="$commits$cur$nl"
      commit_tops="$commit_tops$top$nl"
      # does the commit stage anything itself? -a / -i / -o / -p, pathspecs, --pathspec-from-file
      skipv=""
      for a in "$@"; do
        [ -n "$skipv" ] && { skipv=""; continue; }
        case "$a" in
          '<'*|'>'*|[0-9]'>'*|'&>'*|*'>&'*) case "$a" in '<'|'>'|'>>'|[0-9]'>'|[0-9]'>>'|'<<'|'<<-'|'&>') skipv=1 ;; esac ;;   # a redirect, not a path
          --) self_staging=1; break ;;
          -m|-F|-C|-c|-t|--message|--file|--reuse-message|--reedit-message|--template|--author|--date|\
          --fixup|--squash|--cleanup|--trailer) skipv=1 ;;
          --all|--include|--only|--interactive|--patch|--pathspec-from-file*) self_staging=1 ;;
          --*) ;;
          -?*) c="${a#-}"   # a short cluster, e.g. -am "msg", -qm
               while [ -n "$c" ]; do
                 case "$c" in
                   [aiop]*) self_staging=1 ;;
                   [mFCct]*) [ "${#c}" -eq 1 ] && skipv=1; break ;;
                   [Su]*) break ;;   # -S<keyid> / -u<mode>: the rest is its value
                 esac
                 c="${c#?}"
               done ;;
          *) self_staging=1 ;;   # a pathspec
        esac
      done
      # a first commit in a brand-new project (no commits yet) isn't guarded — nothing to protect
      if [ -n "$switched" ] || git -C "$top" rev-parse -q --verify HEAD >/dev/null; then
        "$here/../scripts/protected-branch.sh" is "$cur" "$top" && blocked="${blocked}commit on $cur$nl"
      fi
      staged="$(git -C "$top" -c core.quotepath=false diff --cached --name-only --diff-filter=A)"
      [ -n "$staged" ] && new_files="$new_files$(printf '%s\n' "$staged" | sed "s|^|$top	|")$nl"
      ;;
  esac
done <<EOF
$segments
EOF

if [ -n "${unparsed:-}" ] || { [ -z "$commits$pushes" ] && printf '%s' "$cmd" | grep -Eq \
   '(^|[^[:alnum:]_./-])git([[:space:]]+(-[Cc][[:space:]]+[^[:space:]]+|-[^[:space:]]+))*[[:space:]]+(commit|push)([^[:alnum:]_-]|$)'; }; then
  unparsed=1; dir="$session_dir"
  # 0.8.3: edits on the central branch are allowed now (write guard warns), so a commit hidden in
  # bash -c / sh -c / eval must not reach it through a click either → on a protected branch, deny
  pb="$("$here/../scripts/protected-branch.sh" check "${dir:-${CLAUDE_PROJECT_DIR:-$PWD}}")"
  if [ "${pb%%	*}" = protected ]; then pbr="${pb#*	}"; blocked="${blocked}a git commit / push inside a wrapped command on ${pbr%%	*}$nl"; fi
fi
[ -n "$new_files$commits$pushes${unparsed:-}$helper_why$merge_why" ] || exit 0

# --- dev plugin 0.9.5: the commit boundary ----------------------------------------------------------
# A repo with bug lifecycle records: before Claude commits, the plugin's own staged check decides
# (closed bugs' changes must not ride along). Fails closed: no answer → no commit through Claude.
boundary_note=""
staged_check() { # TOPLEVEL → "OK<TAB><first warning or nothing>" (commit may go ahead) or "X<TAB><why not>"
  local top="$1" out
  if [ -n "$self_staging" ]; then
    printf 'X\t%s' "this command stages files itself (git add / rm / mv before the commit, or commit -a / -i / -o / paths), so the dev plugin's commit check can't see what the commit will carry.
Stage first (\`git add <paths>\` — explicit paths), then run \`git commit -m \"…\"\` as its own command, without -a or paths."; return
  fi
  # Own deadline, inside the hook's (hooks.json 60 s): when Claude Code's timeout fires, it runs the
  # commit unchecked. Out of time → deny with a way forward (0.9.1). One watchdog timer, as git-status.sh.
  # Budget: at most 50 s, so the answer's parse (node -e, 1–3 s on Windows) still fits in the 60 s.
  local budget=${PG_COMMIT_CHECK_BUDGET:-50} left tmp pid dog
  case "$budget" in ''|*[!0-9]*) budget=50 ;; esac
  budget=$((10#$budget)); [ "$budget" -le 50 ] || budget=50
  left=$(( budget - (SECONDS - t0) )); [ "$left" -ge 1 ] || left=1
  tmp="$(mktemp "${TMPDIR:-/tmp}/pg-boundary.XXXXXX" 2>/dev/null)" || { printf 'X\t%s' "the dev plugin's commit check couldn't start (no temp file)."; return; }
  ( cd "$top" && exec "$here/../scripts/dev-plugin.sh" readiness --boundary staged ) </dev/null >"$tmp" 2>/dev/null &
  pid=$!
  # Out of time: list the tree first (its parents die on TERM), TERM it, then KILL what's left.
  ( sleep "$left"; : >"$tmp.late"; t="$(tree "$pid")"; kill -TERM $t; sleep 1; kill -KILL $t ) >/dev/null 2>&1 &
  dog=$!
  wait "$pid" 2>/dev/null
  [ -f "$tmp.late" ] || kill_tree "$dog"   # on time: stop the watchdog; late: let it finish the KILL
  wait "$dog" 2>/dev/null
  out="$(cat "$tmp")"; rm -f "$tmp"
  if [ -f "$tmp.late" ]; then
    rm -f "$tmp.late"
    printf 'X\t%s' "the dev plugin's commit check didn't finish in time (${left} s), so nothing was committed — an unchecked commit is never let through.
Tell the employee in one line, then retry the same \`git commit\` once. If it times out again: the repo or the machine is slow right now — close other heavy work and try again, or report it (\`platform-guardian:report-bug\`). Don't commit another way yourself."; return
  fi
  case "$out" in
    *'"guardian"'*'dev-plugin-not-installed'*)
      printf 'X\t%s' "the dev plugin (ono-mobile-dev-plugin) isn't installed or enabled, so the commit can't be checked against the bugs' lifecycle. Install or enable it (\`/plugin\`), then \`/reload-plugins\`, and commit again."; return ;;
    *'"guardian"'*'dev-plugin-too-old'*)
      printf 'X\t%s' "the installed dev plugin is too old to check this repo's bug lifecycle. Update it: \`/plugin\` → Installed → ono-mobile-dev-plugin → update, then \`/reload-plugins\`, and commit again."; return ;;
    *'"guardian"'*'node-'*)
      printf 'X\t%s' "Node.js is missing or unsupported, so the dev plugin can't check the commit. Install a supported Node.js (the session start's TOOLS line names it) and commit again."; return ;;
    '{'*'"contract"'*) ;;
    *) printf 'X\t%s' "the dev plugin's commit check gave no answer. Try again; if it keeps failing, report it (\`platform-guardian:report-bug\`)."; return ;;
  esac
  # parsed by the Node.js that just answered (no jq): ready_for_commit, the blockers, the first warning.
  # Anything but an explicit staged "ready" with no blockers is a stop — an unknown outcome never passes.
  printf '%s' "$out" | "${PG_NODE:-node}" -e '
    let s = ""; process.stdin.on("data", d => s += d).on("end", () => {
      let r; try { r = JSON.parse(s); } catch (e) { r = null; }
      if (!r) { console.log("X\tthe dev plugin gave an unreadable answer to the commit check."); return; }
      if (r.boundary !== "staged") {
        console.log("X\tthe installed dev plugin (" + ((r.plugin || {}).version || "?") + ") answers only the pull-request question, not the commit question this repo needs (dev plugin 0.9.5 or later). Update it: `/plugin` → Installed → ono-mobile-dev-plugin → update, then `/reload-plugins`, and commit again."); return;
      }
      const bl = Array.isArray(r.blockers) ? r.blockers : [];
      if (r.status !== "ok" || r.compatible === false || r.ready_for_commit !== true || bl.length) {
        const m = bl.slice(0, 3).map(b => "• " + (b.code || "?") + ": " + (b.message || "")).join("\n");
        console.log("X\tthe dev plugin says this commit cannot go ahead:\n" + (m || "• status " + (r.status || "?") + ", ready_for_commit " + r.ready_for_commit) +
          "\nNothing was staged, unstaged or reverted. Show the employee these lines. Reverting, transferring or reactivating is their decision, asked by the plugin itself; never unstage or revert on your own."); return;
      }
      const w = (Array.isArray(r.warnings) ? r.warnings : [])[0];
      console.log("OK\t" + (w ? (w.code || "") + ": " + (w.message || "") : ""));
    });' 2>/dev/null || printf 'X\t%s' "the dev plugin's commit check gave no answer."
}
if [ -z "$blocked" ]; then
  if [ -n "${unparsed:-}" ]; then
    t="$(git -C "$dir" rev-parse --show-toplevel)" && lifecycle_repo "$t" &&
      blocked_lc="a git commit / push inside a wrapped command can't be checked against this repo's bug lifecycle — run \`git commit\` / \`git push\` as its own command."
  fi
  while [ -z "${blocked_lc:-}" ] && IFS= read -r t; do
    [ -n "$t" ] || continue
    lifecycle_repo "$t" || continue
    v="$(staged_check "$t")"
    case "$v" in
      OK"	"*) [ -n "${v#OK	}" ] && boundary_note="${v#OK	}" ;;
      X"	"*) blocked_lc="${v#X	}" ;;
      *) blocked_lc="the dev plugin's commit check gave no answer." ;;
    esac
  done <<EOF
$(printf '%s' "$commit_tops" | sort -u)
EOF
fi

# the employee asked in chat to include specific files → Claude re-runs with PG_INCLUDE_FILES=1,
# and the employee still confirms them in the permission prompt below
include=""; case "$cmd" in *PG_INCLUDE_FILES=1*) include=1 ;; esac
never="" stray="" included="" seen="$nl"
while IFS="	" read -r top p; do
  [ -n "$p" ] || continue
  case "$seen" in *"$nl$top/$p$nl"*) continue ;; esac
  seen="$seen$top/$p$nl"
  case "$(classify "$p" "$top/$p" "$top")" in
    never) never="$never$p$nl" ;;
    stray) if [ -n "$include" ]; then included="$included$p$nl"; else stray="$stray$p$nl"; fi ;;
  esac
done <<EOF
$new_files
EOF

list() { # list LINES → "a, b, c (+N more)"
  printf '%s' "$1" | awk 'NF { n++; if (n <= 10) out = out (n > 1 ? ", " : "") $0 }
    END { if (n > 10) out = out " (+" n - 10 " more)"; printf "%s", out }'
}
if [ -n "$blocked" ]; then
  emit deny "[platform-guardian] Blocked: $(list "$(printf '%s' "$blocked" | sort -u)") — a protected branch (main, master or this project's central branch). Ono rule: work goes into a PR, never straight onto a protected branch.
Tell the employee in one line. If the work is on the protected branch, offer to move it to a work branch: ask for a short name, then \`git switch -c <name>\` (uncommitted changes move with it), commit there and open a PR. If they really need it, they run the git command themselves."
elif [ -n "${blocked_lc:-}" ]; then
  emit deny "[platform-guardian] Commit stopped: this repo tracks bug lifecycles (dev plugin 0.9.5), and $blocked_lc
If the employee needs this commit now regardless, they run the git command themselves."
elif [ -n "$never" ]; then
  emit deny "[platform-guardian] Blocked: these new files must never be committed — secrets or plugin scratch files (routing/committed-artifacts.json): $(list "$never").
Stage only the other files (list paths explicitly, not \`git add .\`) and add these to .gitignore. If the employee really needs one of them in git, they run the git command themselves."
elif [ -n "$stray" ]; then
  emit deny "[platform-guardian] Left out of the commit: these new files are documents, data or plugin working files, not code: $(list "$stray").
Ono rule: only code goes into a commit unless the employee asks for a file. Stage only the other files (list paths explicitly, not \`git add .\` / \`-A\`) and keep these on disk — don't delete them and don't add them to .gitignore. Then tell the employee in one line which files stayed out. Only if the employee explicitly named a file to include, re-run with that path only: \`PG_INCLUDE_FILES=1 git add <path>\` — the employee then confirms it in a permission prompt; never use it on your own. A project can always commit some paths by listing them in .platform-guardian.json \"commitPaths\"."
else
  # dev plugin 0.9.7: the employee's ready decision already authorised this exact commit / push (its
  # prompt said so: "one commit, push of <branch>, draft PR"). Every deny above still applied; only the
  # second confirmation is dropped. Anything more in the command (a decision, extra files, a merge,
  # an unreadable part) → asked as before.
  if [ -n "$commits$pushes" ] && [ -z "$helper_why$merge_why$included${unparsed:-}" ] && delivery_authorised; then
    printf '{"systemMessage":"%s"}\n' "$(json_esc "[platform-guardian] $( [ -n "$commits" ] && echo "Commit" || echo "Push" ) without a second prompt: your ready decision in the dev plugin already approved this delivery (one commit, push, draft PR). Merge and release still ask you.")"
    exit 0
  fi
  why="$helper_why$merge_why"
  [ -n "$included" ] && why="$why
• Add non-code files to git: $(list "$included") — approve only if YOU asked for these files."
  [ -n "$commits" ] && why="$why
• Commit on $(list "$(printf '%s' "$commits" | sort -u)") — approve only if you asked for a commit (e.g. \"close the session\").${boundary_note:+
  ℹ️ dev plugin: $boundary_note}"
  [ -n "$pushes" ] && why="$why
• Push $(list "$(printf '%s' "$pushes" | sort -u)") to the server — approve only if you asked for it."
  [ -n "${unparsed:-}" ] && why="$why
• Run a git commit or push (inside a command Guardian can't fully read) — approve only if you asked for it, and never onto main, master or the project's main branch."
  [ -n "$why" ] && emit ask "[platform-guardian] Claude wants to:$why
Nothing goes into git or to the server without your OK. Not sure? Choose No and ask Claude why."
fi
exit 0
