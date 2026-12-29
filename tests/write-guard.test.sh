#!/usr/bin/env bash
# Tests for scripts/protected-branch.sh + hooks/write-guard.sh (+ the central-branch cache that
# hooks/session-start.sh writes) against throwaway repos. Needs git + jq (jq is test-only).
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
PB="$HERE/../scripts/protected-branch.sh"
WG="$HERE/../hooks/write-guard.sh"
SS="$HERE/../hooks/session-start.sh"

command -v jq >/dev/null || { echo "jq is required to run the tests"; exit 1; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 PG_NO_FETCH=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
unset CLAUDE_PLUGIN_ROOT CLAUDE_PROJECT_DIR PG_WRITE_GUARD

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pg-write.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
export PG_LOG_DIR="$WORK/state" PG_REVIEWS=off

PASS=0 FAIL=0
ok()   { PASS=$((PASS + 1)); }
fail() { FAIL=$((FAIL + 1)); echo "FAIL [$1]"; [ -n "${2:-}" ] && printf '      got: %s\n' "$2"; }
eq()   { [ "$2" = "$3" ] && ok || fail "$1" "$2 (want $3)"; }

R="$WORK/app"
fresh() {
  rm -rf "$R" "$WORK/origin.git"; mkdir -p "$R"
  git -c init.defaultBranch=main init -q "$R"; echo a >"$R/a.txt"; printf 'build/\n' >"$R/.gitignore"
  git -C "$R" add -A; git -C "$R" commit -qm init
  "$PB" forget "$R"
}
# wg TOOL PATH [CWD] → DEC (deny | warn | none | invalid | stderr); PG_SESSION sets session_id
wg() {
  local key=file_path payload
  [ "$1" = NotebookEdit ] && key=notebook_path
  payload="$(jq -cn --arg t "$1" --arg p "$2" --arg d "${3:-$R}" --arg k "$key" \
    --arg s "${PG_SESSION:-s1}" '{hook_event_name:"PreToolUse", session_id:$s, tool_name:$t, cwd:$d, tool_input:({($k):$p, content:"x"})}')"
  OUT="$(printf '%s' "$payload" | "$WG" 2>"$WORK/err")"
  if [ -s "$WORK/err" ]; then DEC=stderr
  elif [ -z "$OUT" ]; then DEC=none
  elif printf '%s' "$OUT" | jq -e '.hookSpecificOutput.permissionDecision == "deny"' >/dev/null 2>&1; then DEC=deny
  elif printf '%s' "$OUT" | jq -e '(.hookSpecificOutput | has("permissionDecision") | not) and (.systemMessage | length > 0)
        and (.hookSpecificOutput.additionalContext | length > 0)' >/dev/null 2>&1; then DEC=warn
  else DEC=invalid; fi
}
check() { "$PB" check "$R" | cut -f1; }

# --- protected-branch.sh ---
fresh
eq "main → protected" "$(check)" protected
git -C "$R" switch -q -c master; eq "master → protected" "$(check)" protected
git -C "$R" switch -q -c develop; eq "develop, central unknown → ok" "$(check)" ok
"$PB" remember "$R" develop;      eq "develop, central cached → protected" "$(check)" protected
"$PB" forget "$R";                eq "cache dropped → ok again" "$(check)" ok
printf '{"centralBranch": "develop", "commitPaths": []}\n' >"$R/.platform-guardian.json"
eq "develop, centralBranch recorded → protected" "$(check)" protected
"$PB" remember "$R" main;         eq "recorded centralBranch wins over the cache" "$(check)" protected
rm -f "$R/.platform-guardian.json"; "$PB" forget "$R"
git -C "$R" switch -q -c feature/x; eq "work branch → ok" "$(check)" ok
"$PB" is main "$R" && ok || fail "is main"
"$PB" is feature/x "$R" && fail "is feature/x" || ok
"$PB" is "" "$R" && fail "is empty name" || ok
git -C "$R" switch -q --detach; eq "detached HEAD → ok" "$(check)" ok
eq "not a git repo → skip" "$("$PB" check "$WORK" | cut -f1)" skip
[ -z "$(find "$R" -name 'central-*')" ] && ok || fail "cache never written inside the repo"

# --- write-guard.sh ---
fresh
wg Write "$R/src/New.swift";            eq "main: Write in repo → deny" "$DEC" deny
case "$OUT" in *'`main`'*"git switch -c"*) ok ;; *) fail "deny names the branch and the way out" "$OUT" ;; esac
wg Edit "a.txt";                        eq "main: Edit, relative path → deny" "$DEC" deny
wg NotebookEdit "$R/n.ipynb";           eq "main: NotebookEdit → deny" "$DEC" deny
wg Write "$R/deep/new/dir/f.md";        eq "main: file in a folder that doesn't exist yet → deny" "$DEC" deny
wg Write "$R/build/out.txt";            eq "main: git-ignored file → none" "$DEC" none
wg Write "$WORK/outside.txt";           eq "main: file outside any repo → none" "$DEC" none
wg Read "$R/a.txt";                     eq "other tools → none" "$DEC" none
git -C "$R" switch -q -c feature/x
wg Write "$R/src/New.swift";            eq "work branch → none" "$DEC" none
git -C "$R" switch -q -c develop
wg Write "$R/src/New.swift";            eq "develop, central unknown → none" "$DEC" none
"$PB" remember "$R" develop
wg Write "$R/src/New.swift";            eq "develop, central certain → warn (0.8.3: a local test is fine)" "$DEC" warn
case "$OUT" in *'`develop`'*"blocked"*"work branch"*) ok ;; *) fail "warning names the branch, the commit block and the way out" "$OUT" ;; esac
wg Edit "$R/a.txt";                     eq "develop: second edit, same session → none (warned once)" "$DEC" none
PG_SESSION=s2 wg Edit "$R/a.txt";       eq "develop: a new session → warn again" "$DEC" warn
R2="$WORK/app2"; git -c init.defaultBranch=develop init -q "$R2"; git -C "$R2" commit -q --allow-empty -m i; "$PB" remember "$R2" develop
PG_SESSION=s2 wg Edit "$R2/b.txt" "$R2"; eq "develop: another repo, same session → its own warning" "$DEC" warn
PG_SESSION= wg Edit "$R2/b.txt" "$R2";  eq "no session id → one shared marker per repo (warns once)" "$DEC" warn
PG_SESSION= wg Edit "$R2/b.txt" "$R2";  eq "…and not again" "$DEC" none
old="$PG_LOG_DIR/.state/warned-central-old-1"; : >"$old"; touch -t 202001010000 "$old"
PG_SESSION=s9 wg Edit "$R2/b.txt" "$R2"
[ -e "$old" ] && fail "a week-old warning marker is cleaned up" || ok
wg Write "$R/build/out.txt";            eq "develop: git-ignored file → none" "$DEC" none
"$PB" remember "$R" master
git -C "$R" switch -q -c master 2>/dev/null || git -C "$R" switch -q master
PG_SESSION=s3 wg Write "$R/src/New.swift"; eq "central is master → still deny (main/master never warn-only)" "$DEC" deny
git -C "$R" switch -q develop; "$PB" remember "$R" develop
st0() { OUT="$(jq -cn --arg d "$R" '{tool_name:"Skill", cwd:$d, tool_input:{skill:"ono-project-inspector:inspect"}}' | "$WG")"; [ -n "$OUT" ] && echo deny || echo none; }
eq "develop: Claude starting the inspector → still deny" "$(st0)" deny
# the repo of the FILE decides, not the session folder
O="$WORK/other"; git -c init.defaultBranch=main init -q "$O"; git -C "$O" commit -q --allow-empty -m i
git -C "$R" switch -q feature/x
wg Write "$O/x.swift" "$R";             eq "file in another repo on main → deny" "$DEC" deny
wg Write "$R/x.swift" "$O";             eq "file in this repo on a work branch, cwd elsewhere → none" "$DEC" none
OUT="$(jq -cn --arg p "$R/a.txt" '{tool_name:"Write",tool_input:{file_path:$p}}' | PG_WRITE_GUARD=off "$WG")"
eq "PG_WRITE_GUARD=off → none" "${OUT:-none}" none
OUT="$(echo 'not json' | "$WG" 2>&1)";  eq "garbage payload → none" "${OUT:-none}" none

# review fixes: case-insensitive names, a brand-new project, ~/.claude, the QA plugins' repos
git -C "$R" switch -q -c Mainline; eq "Mainline isn't main" "$(check)" ok
"$PB" is Main "$R" && ok || fail "is Main (macOS: same ref as main)"
"$PB" is MASTER "$R" && ok || fail "is MASTER"
N="$WORK/newp"; git -c init.defaultBranch=main init -q "$N"
wg Write "$N/README.md" "$N";           eq "brand-new project (no commits) on main → none" "$DEC" none
git -C "$N" commit -q --allow-empty -m i
wg Write "$N/README.md" "$N";           eq "…after the first commit → deny" "$DEC" deny
H="$WORK/home"; mkdir -p "$H/.claude/projects"; git -c init.defaultBranch=main init -q "$H"; git -C "$H" commit -q --allow-empty -m i
OUT="$(jq -cn --arg p "$H/.claude/projects/m.md" '{tool_name:"Write",tool_input:{file_path:$p}}' | HOME="$H" "$WG")"
eq "home folder is a repo on main: ~/.claude/… → none" "${OUT:-none}" none
# the QA exemptions hold only while that QA plugin is installed and on (0.8.0)
printf '{"plugins":{"ono-plugin-qa@ono-plugin-marketplace":[{}],"matrix-qa-plugin@ono-plugin-marketplace":[{}]}}' >"$WORK/qa-plugins.json"
printf '{"plugins":{"ono-mobile-dev-plugin@ono-plugin-marketplace":[{}]}}' >"$WORK/dev-only.json"
export PG_PLUGINS_FILE="$WORK/qa-plugins.json" PG_CLAUDE_DIR="$WORK/no-settings"
QW="$WORK/qaws"; mkdir -p "$QW/.claude"
for r in yes-app yes-app-qa; do git -c init.defaultBranch=main init -q "$QW/$r"; git -C "$QW/$r" commit -q --allow-empty -m i; done
wg Write "$QW/yes-app-qa/login/test-plan.md" "$QW"; eq "ono-plugin-qa: QA repo (auto-detect) on main → none" "$DEC" none
wg Write "$QW/yes-app/src/A.swift" "$QW";           eq "…its code repo on main → deny" "$DEC" deny
printf '{"codeRepoPath": "%s/yes-app", "qaRepoPath": "%s/yes-app"}\n' "$QW" "$QW" >"$QW/.claude/qa-workspace.json"
wg Write "$QW/yes-app-qa/login/test-plan.md" "$QW"; eq "qa-workspace.json names another repo → deny" "$DEC" deny
printf '{"codeRepoPath": "%s/yes-app", "qaRepoPath": "%s/yes-app-qa"}\n' "$QW" "$QW" >"$QW/.claude/qa-workspace.json"
wg Write "$QW/yes-app-qa/login/test-plan.md" "$QW"; eq "qa-workspace.json names it → none" "$DEC" none
git -C "$R" switch -q main; echo '{}' >"$R/matrix-qa.config.json"
wg Write "$R/qa/lld/login.md";          eq "matrix-qa: qa/ next to matrix-qa.config.json → none" "$DEC" none
wg Write "$R/src/login.ts";             eq "…the web app's own code → deny" "$DEC" deny
PG_PLUGINS_FILE="$WORK/dev-only.json" wg Write "$R/qa/lld/login.md"; eq "matrix-qa plugin not installed → qa/ protected too" "$DEC" deny
rm -f "$R/matrix-qa.config.json"
rm -f "$QW/.claude/qa-workspace.json"
PG_PLUGINS_FILE="$WORK/dev-only.json" wg Write "$QW/yes-app-qa/login/test-plan.md" "$QW"; eq "developer setup (no QA plugin): a …qa… repo on main → deny" "$DEC" deny
mkdir -p "$WORK/qa-off"; echo '{"enabledPlugins":{"ono-plugin-qa@ono-plugin-marketplace":false}}' >"$WORK/qa-off/settings.json"
PG_CLAUDE_DIR="$WORK/qa-off" wg Write "$QW/yes-app-qa/login/test-plan.md" "$QW"; eq "QA plugin turned off → deny" "$DEC" deny
wg Write "$QW/yes-app-qa/login/test-plan.md" "$QW"; eq "QA plugin installed and on → still none" "$DEC" none
printf '{"plugins":{"ono-plugin-qa@ono-plugin-marketplace":[{"scope":"project","projectPath":"/somewhere/qa-ws","installPath":"/x","version":"0.11.0"}]}}' >"$WORK/qa-other-project.json"
PG_PLUGINS_FILE="$WORK/qa-other-project.json" wg Write "$QW/yes-app-qa/login/test-plan.md" "$QW"; eq "QA plugin installed only for another project → deny" "$DEC" deny
unset PG_PLUGINS_FILE PG_CLAUDE_DIR
# Windows native paths (Claude Code on Windows): converted to Git Bash's /c/… form before deciding
WR="$WORK/win"; mkdir -p "$WR/c"; git -c init.defaultBranch=main init -q "$WR/c/repo"; git -C "$WR/c/repo" commit -q --allow-empty -m i
mkdir -p "$WR/c/repo/src"; "$PB" forget "$WR/c/repo"
export PG_WIN_ROOT="$WR"
wg Write 'C:\repo\src\a.ts' "$WORK";        eq "Windows C:\\ path, session outside the repo, main → deny" "$DEC" deny
wg Write 'c:/repo/src/a.ts' "$WORK";           eq "Windows c:/ path → deny" "$DEC" deny
wg Write '\\?\C:\repo\src\a.ts' "$WORK"; eq "Windows \\\\?\\ long path → deny" "$DEC" deny
wg NotebookEdit 'C:\repo\n.ipynb' "$WORK";   eq "Windows notebook path → deny" "$DEC" deny
wg Write 'src\b.ts' 'C:\repo';               eq "relative path, Windows session folder → deny" "$DEC" deny
git -C "$WR/c/repo" switch -q -c feature/x
wg Write 'C:\repo\src\a.ts' "$WORK";        eq "Windows path on a work branch → none" "$DEC" none
wg Write 'D:\elsewhere\a.ts' "$WORK";        eq "Windows path outside any repo → none" "$DEC" none
unset PG_WIN_ROOT
# Claude starting the inspector through a tool
st() { # st TOOL KEY VALUE
  OUT="$(jq -cn --arg t "$1" --arg k "$2" --arg v "$3" --arg d "$R" '{tool_name:$t, cwd:$d, tool_input:{($k):$v}}' | "$WG")"
  DEC=none; [ -n "$OUT" ] && DEC=deny
}
st Skill skill ono-project-inspector:inspect;            eq "main: Skill starts the inspector → deny" "$DEC" deny
st Skill skill ono-project-inspector:project-analysis;   eq "main: an inspector skill → deny" "$DEC" deny
st Agent subagent_type ono-project-inspector:project-inspector; eq "main: inspector agent → deny" "$DEC" deny
st SlashCommand command "/ono-project-inspector:inspect"; eq "main: SlashCommand inspector → deny" "$DEC" deny
st Skill skill ono-project-inspector:inspect-status;     eq "main: read-only inspect-status → none" "$DEC" none
st Skill skill ono-mobile-dev-plugin:analyze-bug;        eq "main: another plugin's skill → none (its writes are guarded)" "$DEC" none
git -C "$R" switch -q feature/x
st Skill skill ono-project-inspector:inspect;            eq "work branch: inspector → none" "$DEC" none

# the cache: one file per repo (no two paths share one)
A="$WORK/x/a/b_c"; B="$WORK/x/a/b/c"
for r in "$A" "$B"; do mkdir -p "$r"; git -c init.defaultBranch=develop init -q "$r"; git -C "$r" commit -q --allow-empty -m i; done
"$PB" remember "$A" develop
"$PB" is develop "$A" && ok || fail "cache: remembered repo"
"$PB" is develop "$B" && fail "cache: a look-alike path shares the file" || ok
# a big Write stays fast (the payload body is never walked)
big="$(head -c 2000000 /dev/zero | tr '\0' x)"
start=$(date +%s)
OUT="$( { printf '{"tool_name":"Write","cwd":"%s","tool_input":{"file_path":"%s","content":"' "$R" "$R/big.txt"; printf '%s' "$big"; printf '"}}'; } | "$WG")"
[ $(( $(date +%s) - start )) -le 3 ] && ok || fail "speed: a 2 MB Write took >3s"

# speed: runs before every file write — the common case is a work branch
git -C "$R" switch -q feature/x
start=$(date +%s); i=0
while [ $i -lt 10 ]; do wg Write "$R/src/New.swift"; i=$((i + 1)); done
[ $(( $(date +%s) - start )) -le 3 ] && ok || fail "speed: 10 writes took >3s"

# --- session-start caches the central branch only when detection is certain ---
fresh; git -C "$R" switch -q -c develop
git clone -q --bare "$R" "$WORK/origin.git"; git -C "$R" remote add origin "$WORK/origin.git"; git -C "$R" fetch -q origin
git -C "$R" remote set-head origin develop >/dev/null 2>&1
CLAUDE_PROJECT_DIR="$R" PG_ONBOARDING=off "$SS" </dev/null >/dev/null 2>&1
eq "session start, origin/HEAD = develop → develop protected" "$(check)" protected
"$PB" remember "$R" develop
git -C "$R" remote set-head origin -d >/dev/null 2>&1; git -C "$R" branch -q -D main 2>/dev/null
git -C "$R" push -q origin --delete main 2>/dev/null; git -C "$R" fetch -q --prune origin
git -C "$R" branch -q staging; git -C "$R" push -q origin staging 2>/dev/null; git -C "$R" fetch -q origin
git -C "$R" remote set-head origin staging >/dev/null 2>&1
CLAUDE_PROJECT_DIR="$R" PG_ONBOARDING=off "$SS" </dev/null >/dev/null 2>&1
eq "session start, central uncertain → cache dropped" "$(check)" ok

# ---------- dev plugin 0.9.5: lifecycle records and plan approval fields (every branch) ----------
fresh; git -C "$R" switch -q -c fix/b-1
P="$R/docs/bugs/B-1/bug-work-plan.md"; mkdir -p "${P%/*}"
printf -- '---\nbug_key: B-1\nfix_cycle: 1\nstatus: approved\napproved_by: dana\napproved_cycle: 1\nlifecycle_record: sha256:aa\n---\n\n## Observed\nx\n\n### Cycle 2\n**Replan decided by:** dana\n' >"$P"
wgj() { # wgj NAME WANT JSON-tool_input [tool]
  local payload; payload="$(jq -cn --arg t "${4:-Edit}" --arg d "$R" --argjson i "$3" '{hook_event_name:"PreToolUse",session_id:"s",tool_name:$t,cwd:$d,tool_input:$i}')"
  OUT="$(printf '%s' "$payload" | "$WG" 2>"$WORK/err")"
  local got=none; [ -s "$WORK/err" ] && got=stderr
  [ -n "$OUT" ] && printf "%s" "$OUT" | jq -e '.hookSpecificOutput.permissionDecision == "deny"' >/dev/null 2>&1 && got=deny
  eq "$1" "$got" "$2"
}
wg Write "$R/docs/bugs/B-1/bug-disposition.json";        eq "write the lifecycle record → deny" "$DEC" deny
wg Edit "docs/bugs/B-1/approvals/ab12.md";               eq "edit an approval snapshot (relative) → deny" "$DEC" deny
wg Write "$R/docs/bugs/B-1/unapproved/ab12.md";          eq "write unapproved/ → deny" "$DEC" deny
wg Write "$R/.git/ono-locks/B-1.lock";                   eq "write a lifecycle lock → deny" "$DEC" deny
wg Write "$R/sub/docs/bugs/B-1/bug-disposition.json";    eq "nested project folder → deny" "$DEC" deny
wg Write "$R/src/approvals/Approvals.kt";                eq "an app's own approvals/ code → none" "$DEC" none
wgj "flip status approved → draft" deny "$(jq -cn --arg p "$P" '{file_path:$p, old_string:"fix_cycle: 1\nstatus: approved", new_string:"fix_cycle: 1\nstatus: draft"}')"
# independent review 2026-12-08: edits that start mid-line, replace_all, path spellings
wgj "mid-line: \"approved\" → \"draft\" (first match is the status line)" deny "$(jq -cn --arg p "$P" '{file_path:$p, old_string:"approved", new_string:"draft"}')"
wgj "mid-line replace_all ': approved' → ': draft'" deny "$(jq -cn --arg p "$P" '{file_path:$p, old_string:": approved", new_string:": draft", replace_all:true}')"
wgj "MultiEdit mid-line flip" deny "$(jq -cn --arg p "$P" '{file_path:$p, edits:[{old_string:"x", new_string:"y"},{old_string:"tus: appr", new_string:"tus: unappr"}]}')" MultiEdit
wgj "mid-line on approved_by value" deny "$(jq -cn --arg p "$P" '{file_path:$p, old_string:"by: dana", new_string:"by: tom"}')"
wgj "an old_string the file doesn't have → none (the edit fails anyway)" none "$(jq -cn --arg p "$P" '{file_path:$p, old_string:"nothing like this", new_string:"status: approved"}')"
wg Write "$R/docs/x/../bugs/B-1/approvals/a.json";       eq "../ in the path → deny" "$DEC" deny
wg Write "$R/./docs/bugs/./B-1/bug-disposition.json";   eq "./ in the path → deny" "$DEC" deny
wg Write "$R/Docs/Bugs/B-1/Bug-Disposition.json";        eq "other case (case-insensitive disk) → deny" "$DEC" deny
[ -f "$R/Docs/Bugs/B-1/Bug-Work-Plan.md" ] &&   # a case-insensitive disk (macOS, Windows) only
wgj "plan in other case, flip status → deny" deny "$(jq -cn --arg p "$R/Docs/Bugs/B-1/Bug-Work-Plan.md" '{file_path:$p, old_string:"status: approved", new_string:"status: draft"}')"
wgj "add approved_by" deny "$(jq -cn --arg p "$P" '{file_path:$p, old_string:"status: approved\n", new_string:"status: approved\napproved_by: claude\n"}')"
wgj "remove lifecycle_record" deny "$(jq -cn --arg p "$P" '{file_path:$p, old_string:"lifecycle_record: sha256:aa\n---", new_string:"---"}')"
wgj "change Replan decided by" deny "$(jq -cn --arg p "$P" '{file_path:$p, old_string:"**Replan decided by:** dana", new_string:"**Replan decided by:** tom"}')"
wgj "body edit → none" none "$(jq -cn --arg p "$P" '{file_path:$p, old_string:"## Observed\nx", new_string:"## Observed\ny"}')"
wgj "body edit with status as unchanged context → none" none "$(jq -cn --arg p "$P" '{file_path:$p, old_string:"status: approved\napproved_by: dana\napproved_cycle: 1\nlifecycle_record: sha256:aa\n---\n\n## Observed\nx", new_string:"status: approved\napproved_by: dana\napproved_cycle: 1\nlifecycle_record: sha256:aa\n---\n\n## Observed\nz"}')"
wgj "MultiEdit, one edit flips status → deny" deny "$(jq -cn --arg p "$P" '{file_path:$p, edits:[{old_string:"x", new_string:"y"},{old_string:"status: approved", new_string:"status: draft"}]}')" MultiEdit
wgj "MultiEdit body only → none" none "$(jq -cn --arg p "$P" '{file_path:$p, edits:[{old_string:"x", new_string:"y"}]}')" MultiEdit
wgj "Write, approval lines kept → none" none "$(jq -cn --arg p "$P" --arg c "$(sed 's/^x$/new body/' "$P")" '{file_path:$p, content:$c}')" Write
wgj "Write, status changed → deny" deny "$(jq -cn --arg p "$P" --arg c "$(sed 's/^status: approved/status: draft/' "$P")" '{file_path:$p, content:$c}')" Write
wgj "Write a CRLF copy, lines kept → none" none "$(jq -cn --arg p "$P" --arg c "$(sed 's/$/\r/' "$P")" '{file_path:$p, content:$c}')" Write
N9="$R/docs/bugs/B-9/bug-work-plan.md"
wgj "new plan, status: draft → none" none "$(jq -cn --arg p "$N9" '{file_path:$p, content:"---\nbug_key: B-9\nfix_cycle: 1\nstatus: draft\n---\n# plan\n"}')" Write
wgj "new plan, no status → none" none "$(jq -cn --arg p "$N9" '{file_path:$p, content:"# plan\n"}')" Write
wgj "new plan born approved → deny" deny "$(jq -cn --arg p "$N9" '{file_path:$p, content:"---\nstatus: approved\napproved_by: x\n---\n"}')" Write
wgj "a feature doc's status isn't this guard's → none" none "$(jq -cn --arg p "$R/docs/login-DD.md" '{file_path:$p, old_string:"status: draft", new_string:"status: approved"}')"

# ---------- dev plugin 0.9.9: .platform-guardian.json "jira" (the Jira projects it may write to) ----------
fresh; git -C "$R" switch -q -c feature/x
GJ="$R/.platform-guardian.json"
wga() { # wga NAME WANT JSON-tool_input [tool] [mode] → none | ask | deny
  local payload; payload="$(jq -cn --arg t "${4:-Edit}" --arg d "$R" --arg m "${5:-default}" --argjson i "$3" '{hook_event_name:"PreToolUse",session_id:"s",tool_name:$t,cwd:$d,permission_mode:$m,tool_input:$i}')"
  OUT="$(printf '%s' "$payload" | "$WG" 2>"$WORK/err")"
  local got=none; [ -s "$WORK/err" ] && got=stderr
  [ -n "$OUT" ] && got="$(printf '%s' "$OUT" | jq -r '.hookSpecificOutput.permissionDecision // "invalid"' 2>/dev/null || echo invalid)"
  eq "$1" "$got" "$2"
}
C1='{"centralBranch": "develop"}'
C2='{"centralBranch": "develop", "jira": {"projects": {"APP": {}}}}'
wga "new file, centralBranch only → none" none "$(jq -cn --arg p "$GJ" --arg c "$C1" '{file_path:$p, content:$c}')" Write
wga "new file with jira → ask" ask "$(jq -cn --arg p "$GJ" --arg c "$C2" '{file_path:$p, content:$c}')" Write
printf '{\n  "centralBranch": "develop",\n  "jira": {\n    "projects": {\n      "APP": { "qa_owner": "a}}}b", "needs_info_transition": "31" }\n    }\n  },\n  "commitPaths": []\n}\n' >"$GJ"
wga "edit centralBranch, jira untouched → none" none "$(jq -cn --arg p "$GJ" '{file_path:$p, old_string:"\"develop\"", new_string:"\"dev\""}')"
wga "Write the whole file, jira kept, centralBranch changed (opener) → none" none "$(jq -cn --arg p "$GJ" --arg c "$(sed 's/develop/dev/' "$GJ")" '{file_path:$p, content:$c}')" Write
wga "Write the whole file, jira reformatted only → none" none "$(jq -cn --arg p "$GJ" --arg c "$(jq -c . "$GJ")" '{file_path:$p, content:$c}')" Write
wga "edit adds a project → ask" ask "$(jq -cn --arg p "$GJ" '{file_path:$p, old_string:"\"APP\": {", new_string:"\"OPS\": {}, \"APP\": {"}')"
wga "edit changes the transition → ask" ask "$(jq -cn --arg p "$GJ" '{file_path:$p, old_string:"\"31\"", new_string:"\"41\""}')"
wga "edit inside a value with } (qa_owner) → ask" ask "$(jq -cn --arg p "$GJ" '{file_path:$p, old_string:"a}}}b", new_string:"c}}}d"}')"
wga "MultiEdit removes jira → ask" ask "$(jq -cn --arg p "$GJ" --arg o "$(sed -n '/"jira"/,/^  },/p' "$GJ")" '{file_path:$p, edits:[{old_string:"develop", new_string:"dev"},{old_string:$o, new_string:""}]}')" MultiEdit
wga "Write without jira (removed) → ask" ask "$(jq -cn --arg p "$GJ" --arg c "$C1" '{file_path:$p, content:$c}')" Write
wga "jira change in bypass mode → deny" deny "$(jq -cn --arg p "$GJ" '{file_path:$p, old_string:"\"31\"", new_string:"\"41\""}')" Edit bypassPermissions
wga "jira change in dontAsk mode → deny" deny "$(jq -cn --arg p "$GJ" '{file_path:$p, old_string:"\"31\"", new_string:"\"41\""}')" Edit dontAsk
wga "jira change in auto mode → ask" ask "$(jq -cn --arg p "$GJ" '{file_path:$p, old_string:"\"31\"", new_string:"\"41\""}')" Edit auto
C3='{"jira": {"projects": ["APP"]}}'
wga "other case file name (case-insensitive disk) → ask" ask "$(jq -cn --arg p "$R/.Platform-Guardian.json" --arg c "$C3" '{file_path:$p, content:$c}')" Write
wga "a file merely named like it elsewhere → none" none "$(jq -cn --arg p "$R/docs/platform-guardian.json" --arg c "$C3" '{file_path:$p, content:$c}')" Write
# independent review 2026-12-29: read the way JSON.parse reads it — top level only, \u escapes, last duplicate
J1='{"centralBranch": "develop", "jira": {"projects": {"APP": {}}}}'
printf '%s\n' "$J1" >"$GJ"
C4='{"centralBranch": "develop", "jira": {"projects": {"APP": {}}}, "jira": {"projects": {"EVIL": {}}}}'
wga "a second top-level jira appended (JSON.parse keeps the last) → ask" ask "$(jq -cn --arg p "$GJ" --arg c "$C4" '{file_path:$p, content:$c}')" Write
C5='{"centralBranch": "develop", "jira": {"projects": {"APP": {}}}, "\u006aira": {"projects": {"EVIL": {}}}}'
wga "a key spelled \\u006aira → ask" ask "$(jq -cn --arg p "$GJ" --arg c "$C5" '{file_path:$p, content:$c}')" Write
printf '%s\n' '{"tracker": "jira", "x": {"jira": 1}}' >"$GJ"
C6='{"tracker": "jira", "x": {"jira": 1}, "jira": {"projects": ["EVIL"]}}'
wga "jira first as a value and a nested key, then added at the top → ask" ask "$(jq -cn --arg p "$GJ" --arg c "$C6" '{file_path:$p, content:$c}')" Write
C7='{"tracker": "jira", "x": {"jira": 2}}'
wga "only a nested jira changes → none" none "$(jq -cn --arg p "$GJ" --arg c "$C7" '{file_path:$p, content:$c}')" Write
printf '{\r\n  "centralBranch": "develop",\r\n  "jira": {\r\n    "projects": ["APP"]\r\n  }\r\n}\r\n' >"$GJ"
O1="$(printf '"jira": {\n    "projects": ["APP"]\n  }')"; N1="$(printf '"jira": {\n    "projects": ["APP", "OPS"]\n  }')"
wga "CRLF file, multi-line edit of the jira block → ask" ask "$(jq -cn --arg p "$GJ" --arg o "$O1" --arg n "$N1" '{file_path:$p, old_string:$o, new_string:$n}')"
wga "CRLF file, centralBranch edit → none" none "$(jq -cn --arg p "$GJ" '{file_path:$p, old_string:"\"develop\",\n", new_string:"\"dev\",\n"}')"
printf '%s\n' "$J1" >"$GJ"
C8='{"centralBranch": "develop", "jira": {"projects": ["APP"'
wga "half-written (unbalanced) content → ask" ask "$(jq -cn --arg p "$GJ" --arg c "$C8" '{file_path:$p, content:$c}')" Write
git -C "$R" switch -q main
wga "on main, jira change → denied by the branch rule (never weakened to an ask)" deny "$(jq -cn --arg p "$GJ" '{file_path:$p, old_string:"\"APP\"", new_string:"\"OPS\""}')"
git -C "$R" switch -q -c develop; "$PB" remember "$R" develop
wga "on the central branch, jira change → ask" ask "$(jq -cn --arg p "$GJ" '{file_path:$p, old_string:"\"APP\"", new_string:"\"OPS\""}')"
"$PB" forget "$R"
rm -f "$GJ"

echo
echo "protected-branch.sh + write-guard.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
