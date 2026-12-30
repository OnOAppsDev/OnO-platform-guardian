#!/usr/bin/env bash
# Combined Guardian × dev plugin check, run locally against a real dev plugin checkout — no install.
# Not part of run-all.sh / CI (CI has no dev plugin): run it before a coordinated release.
#
#   tests/dev-plugin-integration.sh <dev-plugin-dir> [node]
#
# Builds a repo with the dev plugin's OWN code (its bug fixtures + bug-transition.ts): bug BUG-43
# active and approved, bug BUG-44 closed by `bug-transition.ts apply close`, BUG-44's change to
# CartBadge.kt left in the working tree. Then runs Guardian's real hooks and scripts on it, with that
# plugin as the installed one. Covers INT-05/06 (closed bug offered?), INT-09 (closed work staged),
# INT-19 (0.9.4 vs 0.9.5 answers), the record rules and the decision prompt. Needs Node.js 22.18+.
# A plugin without scripts/bug-transition.ts (0.9.4 and older) skips the fixture and only checks
# that nothing new fires in a repo without lifecycle records.
set -u
DP="$(cd "${1:?usage: dev-plugin-integration.sh <dev-plugin-dir> [node]}" && pwd)"
NODE="${2:-node}"
HERE="$(cd "$(dirname "$0")" && pwd)"; G="$HERE/.."
command -v jq >/dev/null || { echo "jq is required"; exit 1; }
WORK="$(mktemp -d "${TMPDIR:-/tmp}/pg-int.XXXXXX")"; trap 'rm -rf "$WORK"' EXIT
VER="$(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' "$DP/.claude-plugin/plugin.json" | head -n 1)"
printf '{"version":2,"plugins":{"ono-mobile-dev-plugin@ono-plugin-marketplace":[{"scope":"user","installPath":"%s","version":"%s"}]}}' "$DP" "$VER" >"$WORK/plugins.json"
export PG_PLUGINS_FILE="$WORK/plugins.json" PG_NODE="$NODE" CLAUDE_PLUGIN_ROOT="$G" PG_LOG_DIR="$WORK/state"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$WORK/claude"; export PG_CLAUDE_DIR="$WORK/claude"   # no user settings from this machine
PASS=0 FAIL=0
ok()  { PASS=$((PASS + 1)); echo "PASS  $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL  $1"; [ -n "${2:-}" ] && printf '      %s\n' "$2" | head -c 600 && echo; }
F="$WORK/app"
hook() { # hook CMD [MODE] → "decision | reason"
  jq -cn --arg c "$1" --arg d "$F" --arg m "${2:-default}" \
    '{session_id:"s",cwd:$d,permission_mode:$m,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}' \
    | "$G/hooks/pre-tool-use.sh" | jq -r '.hookSpecificOutput | .permissionDecision + " | " + .permissionDecisionReason' 2>/dev/null
}
is() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "$2" ;; esac; }
# dhook CMD [MODE] [PLUGIN-DIR] → the dev plugin's own confirm-decision-calls decision (0.9.7+), "" for none
dhook() {
  jq -cn --arg c "$1" --arg d "$F" --arg m "${2:-default}" \
    '{session_id:"s",cwd:$d,permission_mode:$m,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}' \
    | PATH="$(dirname "$(command -v "$NODE")"):$PATH" CLAUDE_PLUGIN_ROOT="${3:-$DP}" bash "${3:-$DP}/hooks/confirm-decision-calls.sh" \
    | jq -r '.hookSpecificOutput.permissionDecision // ""' 2>/dev/null
}
DEV097=""; [ -f "$DP/hooks/confirm-decision-calls.sh" ] && DEV097=1
# 0.9.10+ (by version, so a regression in the plugin's answer fails instead of switching branches)
case "$VER" in 0.[0-8].*|0.9.[0-9]|0.9.[0-9][!0-9]*) DEV0910= ;; *) DEV0910=1 ;; esac
# the dev plugin this session loaded (session-start.sh records it per session; payloads use session "s")
devrec() { mkdir -p "$PG_LOG_DIR/.state"; printf '%s\n' "$1" >"$PG_LOG_DIR/.state/dev-root-s"; }
devrec "$DP"

echo "dev plugin $VER at $DP"
if [ ! -f "$DP/scripts/bug-transition.ts" ]; then
  mkdir -p "$F"; git -c init.defaultBranch=main init -q "$F"; echo a >"$F/a.kt"
  git -C "$F" add a.kt; git -C "$F" -c user.name=t -c user.email=t@t commit -qm i; git -C "$F" switch -q -c work
  echo b >>"$F/a.kt"; git -C "$F" add a.kt
  is "pre-0.9.5: no lifecycle records → commit asked as before, no staged check" "$(hook 'git commit -m x')" "ask | "
  echo; echo "dev-plugin-integration ($VER): $PASS passed, $FAIL failed"; [ "$FAIL" -eq 0 ]; exit
fi

# the fixture, built by the plugin's own modules (imported by absolute path; nothing is written into the plugin)
cat >"$WORK/make.ts" <<EOF
import { execFileSync } from "child_process";
import { mkdirSync, readFileSync, writeFileSync } from "fs";
import { join, dirname } from "path";
import { approveThroughHistory } from "$DP/scripts/bug-fixture.ts";
import { writeTaskState, writeCheckpoint } from "$DP/scripts/task-state.ts";
import { preview, apply } from "$DP/scripts/bug-transition.ts";
const root = process.argv[2];
const MAIN = "app/src/main/java/com/acme/checkout/CheckoutTotals.kt", TEST = "app/src/test/java/com/acme/checkout/CheckoutTotalsTest.kt", OTHER = "app/src/main/java/com/acme/cart/CartBadge.kt";
const REPRO = "The reported reproduction path no longer fails: with SAVE10 applied, checkout shows the discounted total";
const PLAN = readFileSync("$DP/scripts/fixtures/bug-work-plans/bwp-cycle1.md", "utf-8").replace("| T1 | S | T1's test passes; existing totals tests pass |", \`| T1 | S | \${REPRO}; T1's test passes |\`);
const git = (...a: string[]) => execFileSync("git", ["-C", root, ...a], { encoding: "utf-8" }).trim();
for (const f of [MAIN, TEST, OTHER]) { mkdirSync(join(root, dirname(f)), { recursive: true }); writeFileSync(join(root, f), "// v0\n"); }
git("init", "-q", "-b", "main"); git("config", "user.email", "t@t"); git("config", "user.name", "t"); git("config", "core.autocrlf", "false");
git("add", "-A"); git("commit", "-qm", "base"); git("checkout", "-qb", "fix/bug-43");
const p = join(root, "docs/bugs/BUG-43/bug-work-plan.md"); mkdirSync(dirname(p), { recursive: true }); writeFileSync(p, PLAN); approveThroughHistory(p);
git("add", "-A"); git("commit", "-qm", "plan");
const p77 = join(root, "docs/bugs/BUG-44/bug-work-plan.md"); mkdirSync(dirname(p77), { recursive: true });
writeFileSync(p77, PLAN.replace(/BUG-43/g, "BUG-44").replace("\`app/src/main/java/com/acme/checkout/CheckoutTotals.kt\` | T1 |", "\`app/src/main/java/com/acme/checkout/CheckoutTotals.kt\`, \`app/src/main/java/com/acme/cart/CartBadge.kt\` | T1 |"));
approveThroughHistory(p77);
const W77 = "bug:BUG-44";
writeFileSync(join(root, OTHER), "// BUG-44 badge change\n");
const s = writeTaskState(root, W77, "T2", "in-progress", { platform: "android" } as any, p77, { mode: "start" });
writeCheckpoint(root, W77, "T2", s.runId, "plan", { expectedFiles: [OTHER, MAIN], steps: [{ id: "s1", description: "change", files: [OTHER, MAIN], basis: [] }] } as any, p77);
writeCheckpoint(root, W77, "T2", s.runId, "step", { stepId: "s1" } as any, p77);
writeTaskState(root, W77, "T2", "failed", { platform: "android", blockers: ["out of scope"] } as any, p77);
const c = preview({ root, work: W77, transition: "close" } as any);
console.log(apply({ root, work: W77, transition: "close", expect: c.token, by: "dana", reason: "separate ticket" } as any).outcome);
EOF
out="$(cd "$DP/scripts" && "$NODE" --no-warnings "$WORK/make.ts" "$F" 2>&1)"
case "$out" in ABANDONED|CLOSED|CANCELLED) ok "fixture: BUG-44 closed by bug-transition.ts ($out)" ;; *) bad "fixture" "$out"; exit 1 ;; esac
OTHER=app/src/main/java/com/acme/cart/CartBadge.kt

# INT-05 / INT-06: the session start never offers the closed bug
rs="$(cd "$F" && "$G/scripts/resume-state.sh")"
case "$rs" in *"bug BUG-44"*) bad "INT-05 closed bug not offered at session start" "$rs" ;; *) ok "INT-05 closed bug not offered at session start" ;; esac
is "INT-05 the active bug is still offered" "$rs" "bug BUG-43"
# the plugin agrees: its own start refuses the closed bug
st="$("$NODE" --no-warnings "$DP/scripts/analyze-bug.ts" start bug:BUG-44 --root "$F" --qa-repo "$DP/scripts/fixtures/qa-bugs/acme-qa" 2>/dev/null)"
is "INT-05 analyze-bug.ts start → BUG_CLOSED" "$st" "BUG_CLOSED"

# INT-09: the closed bug's change staged → the commit is stopped with the plugin's message
git -C "$F" add "$OTHER"
is "INT-09 closed work staged → commit denied (CLOSED_WORK_STAGED)" "$(hook 'git commit -m wip')" "CLOSED_WORK_STAGED: bug:BUG-44 is closed"
is "INT-09 add && commit in one command → stage first" "$(hook "git add $OTHER && git commit -m wip")" "Stage first"
git -C "$F" reset -q
# the bugs' records are staged with their documents, the closed change stays in the working tree
git -C "$F" add docs/bugs
is "lifecycle records are committed with the bug's documents (not held back)" "$(hook 'git add docs/bugs/BUG-44')" ""
r="$(hook 'git commit -m docs')"
is "records staged, closed change unstaged → commit asked, plugin warning shown" "$r" "ask | "
git -C "$F" reset -q

# the decision prompt and the record rules
if [ -z "$DEV097" ]; then
  is "bug-transition apply → the employee's click" "$(hook "node $DP/scripts/bug-transition.ts apply reactivate bug:BUG-44 --root . --expect t --by dana --reason 'needed after all'")" "ask | "
  is "bug-transition apply in auto mode → the employee's click" "$(hook "node $DP/scripts/bug-transition.ts apply reactivate bug:BUG-44 --expect t --by dana" auto)" "ask | "
else
  # 0.9.7: one prompt — the dev plugin's own hook asks (with what is decided); Guardian adds no second text
  c="node --no-warnings \"$DP/scripts/bug-transition.ts\" apply reactivate bug:BUG-44 --root . --expect t --by \"dana d@x\" --reason needed"
  is "0.9.7 bug-transition apply: Guardian adds no second prompt text" "[$(hook "$c" auto)]" "[]"
  is "0.9.7 bug-transition apply: the dev plugin's hook asks (the employee's click)" "$(dhook "$c" auto)" "ask"
  c="node --no-warnings \"$DP/scripts/edit-approval.ts\" approve bug:BUG-43 --root . --by \"dana d@x\" --plan-fingerprint sha256:ab"
  is "0.9.7 plan + fix-cycle approval: Guardian silent" "[$(hook "$c" auto)]" "[]"
  is "0.9.7 plan + fix-cycle approval: the dev plugin asks" "$(dhook "$c" auto)" "ask"
  # Bug-Transition.ts runs the real helper on a case-insensitive disk: 0.9.7's guard missed it, so
  # Guardian asks; 0.9.8+ denies any other spelling itself, so Guardian stands down. Never no answer.
  c="node --no-warnings \"$DP/scripts/Bug-Transition.ts\" apply close bug:BUG-43 --root . --expect t --by d"
  if [ "$(dhook "$c" auto)" = deny ]; then
    is "0.9.8+ a mis-spelled helper (Bug-Transition.ts): denied by the dev plugin, Guardian silent" "[$(hook "$c" auto)]" "[]"
  else
    is "0.9.7 a spelling the dev guard misses (Bug-Transition.ts) → Guardian asks" "$(hook "$c" auto)" "ask | "
  fi
  devrec /old/ono-mobile-dev-plugin/0.9.6
  c="node --no-warnings \"$DP/scripts/bug-transition.ts\" apply reactivate bug:BUG-44 --root . --expect t --by \"dana d@x\" --reason needed"
  is "0.9.7 installed, but the session runs an older one → Guardian asks" "$(hook "$c" auto)" "ask | "
  devrec "$DP"
  # a merge only mentioned in a decision's --reason: 0.9.8's guard asks with merge text only → Guardian
  # refuses (one click must name the decision); 0.9.7 asks "ONO DECISION —" → Guardian stands down
  c="node --no-warnings \"$DP/scripts/bug-transition.ts\" apply reactivate bug:BUG-44 --root . --expect t --by \"dana d@x\" --reason \"then gh pr merge 5\""
  case "$(jq -cn --arg c "$c" --arg d "$F" '{session_id:"s",cwd:$d,permission_mode:"auto",hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}' | PATH="$(dirname "$(command -v "$NODE")"):$PATH" CLAUDE_PLUGIN_ROOT="$DP" bash "$DP/hooks/confirm-decision-calls.sh" | jq -r '.hookSpecificOutput.permissionDecisionReason // ""')" in
    "ONO DECISION"*) is "decision with a merge in --reason: the dev prompt names it → Guardian silent" "[$(hook "$c" auto)]" "[]" ;;
    *) is "decision with a merge in --reason: the dev prompt doesn't name it → Guardian denies" "$(hook "$c" auto)" "deny | " ;;
  esac
  c="S=$DP/scripts/bug-transition.ts; node \$S apply close bug:BUG-43 --expect t --by d"
  is "0.9.7 a decision through a variable: denied by the dev plugin" "$(dhook "$c" auto)" "deny"
  # 0.9.9: a bug plan never approved, with no evidence snapshot → the dev plugin denies its approval
  # (the expected result's source is unknown); Guardian stands down on that deny, adds nothing
  if grep -q planApprovalWithoutEvidence "$DP/hooks/lib/decision-call-guard.mjs"; then
    mkdir -p "$F/docs/bugs/BUG-45"; sed 's/BUG-43/BUG-45/g' "$F/docs/bugs/BUG-43/bug-work-plan.md" >"$F/docs/bugs/BUG-45/bug-work-plan.md"
    c="node --no-warnings \"$DP/scripts/work-approval.ts\" approve docs/bugs/BUG-45/bug-work-plan.md --by \"dana d@x\" --fingerprint sha256:ab"
    is "0.9.9 plan approval without an evidence snapshot: denied by the dev plugin" "$(dhook "$c" auto)" "deny"
    is "0.9.9 plan approval without an evidence snapshot: Guardian silent" "[$(hook "$c" auto)]" "[]"
    rm -rf "$F/docs/bugs/BUG-45"
    # a Jira write through the REST API: the dev plugin refuses it (only its MCP tracker guard checks
    # writes); Guardian never allows it on its side
    c="curl -s -X POST https://acme.atlassian.net/rest/api/3/issue/BUG-43/comment -d @c.json"
    is "0.9.9 Jira REST write from the shell: denied by the dev plugin" "$(dhook "$c" auto)" "deny"
    case "$(hook "$c" auto)" in allow*) bad "0.9.9 Jira REST write: Guardian never allows it" ;; *) ok "0.9.9 Jira REST write: Guardian never allows it" ;; esac
  fi
fi
is "bug-transition apply in bypass mode → denied" "$(hook "node $DP/scripts/bug-transition.ts apply reactivate bug:BUG-44 --expect t --by dana" bypassPermissions)" "deny | "
is "rm the lifecycle record → denied" "$(hook 'rm docs/bugs/BUG-44/bug-disposition.json')" "deny | "
wg="$(jq -cn --arg d "$F" --arg p "$F/docs/bugs/BUG-44/bug-disposition.json" '{tool_name:"Write",cwd:$d,tool_input:{file_path:$p,content:"{}"}}' | "$G/hooks/write-guard.sh")"
is "Write the lifecycle record → denied" "$wg" '"deny"'

# a record that vanished → stop, not continuation
mv "$F/docs/bugs/BUG-44/bug-disposition.json" "$WORK/rec.json"
is "record gone → session start says stop" "$(cd "$F" && "$G/scripts/resume-state.sh")" "BUG-44 · stopped"
mv "$WORK/rec.json" "$F/docs/bugs/BUG-44/bug-disposition.json"

# ---- 0.9.7: delivery authorised in advance, with the dev plugin's REAL guard code -------------------
# The plugin's hooks and plugin.json as shipped; its two helpers the guard asks (feature-qa-handoff.ts,
# pr-readiness.ts) are stand-ins (as in its own decision-call-guard tests), so the ready decision can be
# set without a whole feature flow. Guardian's real hook asks the real guard about the real command.
if [ -n "$DEV097" ]; then
  S7="$WORK/dev097"; mkdir -p "$S7/scripts"; cp -R "$DP/hooks" "$DP/.claude-plugin" "$S7/"
  ready() { # ready <next> <ready_for_pr>
    printf 'console.log(JSON.stringify({ next: "%s" }));\n' "$1" >"$S7/scripts/feature-qa-handoff.ts"
    printf 'console.log(JSON.stringify({ ready_for_pr: %s }));\n' "$2" >"$S7/scripts/pr-readiness.ts"
  }
  printf '{"version":2,"plugins":{"ono-mobile-dev-plugin@ono-plugin-marketplace":[{"scope":"user","installPath":"%s","version":"%s"}]}}' "$S7" "$VER" >"$WORK/plugins7.json"
  devrec "$S7"
  F="$WORK/feat"; mkdir -p "$F/docs/tasks" "$F/src"
  git -C "$WORK" init -q -b main feat; git -C "$F" config user.email t@t; git -C "$F" config user.name t
  echo a >"$F/src/a.kt"; git -C "$F" add -A; git -C "$F" commit -qm base; git -C "$F" switch -qc feature/cart
  printf '{"tasks":{"T1":{"state":"complete","execution":{"baseline":{"branch":"feature/cart"}}}}}\n' >"$F/docs/tasks/cart-task-state.json"
  echo b >>"$F/src/a.kt"; git -C "$F" add src/a.kt
  # a real origin: 0.9.8+ resolves the push destination from git config and refuses an unconfigured remote
  git init -q --bare "$WORK/origin.git"; git -C "$F" remote add origin "$WORK/origin.git"
  hj() { # hj CMD [MODE] → Guardian's raw output
    jq -cn --arg c "$1" --arg d "$F" --arg m "${2:-auto}" \
      '{session_id:"s",cwd:$d,permission_mode:$m,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}' \
      | PG_PLUGINS_FILE="$WORK/plugins7.json" "$G/hooks/pre-tool-use.sh"
  }
  ready approve false
  is "0.9.7 no ready decision yet → Guardian asks for the commit" "$(hj 'git commit -m "feat(cart): add"')" '"permissionDecision":"ask"'
  ready done true
  is "0.9.7 ready decision current → the commit needs no second prompt" "$(hj 'git commit -m "feat(cart): add"')" '"systemMessage":"[platform-guardian] Commit without a second prompt'
  is "0.9.7 ready → the plugin's own guard allows the same commit" "$(dhook 'git commit -m "feat(cart): add"' auto "$S7")" "allow"
  is "0.9.7 ready → push of the work branch, no second prompt" "$(hj 'git push -u origin feature/cart')" '"systemMessage"'
  is "0.9.7 ready → push of ANOTHER branch is asked" "$(hj 'git push origin feature/other')" '"permissionDecision":"ask"'
  is "0.9.7 ready → pushing a tag is asked" "$(hj 'git push origin v1.2.0')" '"permissionDecision":"ask"'
  is "0.9.7 ready → commit -a (not the delivery form) is asked" "$(hj 'git commit -am x')" '"permissionDecision":"ask"'
  is "0.9.7 ready → commit --amend is asked" "$(hj 'git commit --amend -m x')" '"permissionDecision":"ask"'
  is "0.9.7 ready → gh pr merge is asked" "$(hj 'gh pr merge 12 --squash')" '"permissionDecision":"ask"'
  is "0.9.7 ready → gh release create is asked" "$(hj 'gh release create v1.2.0')" '"permissionDecision":"ask"'
  c="node --no-warnings \"$S7/scripts/work-approval.ts\" approve docs/x.md --by \"dana d@x\" --fingerprint sha256:ab && gh pr merge 12"
  is "0.9.7 decision + merge in one command → denied (one click, two decisions)" "$(hj "$c")" '"permissionDecision":"deny"'
  is "0.9.7 ready → gh pr merge in bypass mode is denied" "$(hj 'gh pr merge 12' bypassPermissions)" '"permissionDecision":"deny"'
  is "0.9.7 ready → the draft PR needs nothing from Guardian" "[$(hj 'gh pr create --draft --base "main" --title "feat(cart): add" --body-file "/tmp/b.md"')]" "[]"
  git -C "$F" config remote.origin.push refs/heads/feature/cart:refs/heads/main
  is "0.9.7 ready, but a push refspec sends the branch to main → denied" "$(hj 'git push origin feature/cart')" '"permissionDecision":"deny"'
  git -C "$F" config --unset remote.origin.push
  # RC-F1: 0.9.7 / 0.9.8 authorise exactly `git commit -m "<msg>"` — a Co-Authored-By trailer (second -m)
  # falls outside it → asked once, never silent. 0.9.9 authorises one or more -m (and \" inside a message):
  # the plugin's guard allows it, so Guardian adds no prompt. 0.9.10 also authorises a quoted heredoc
  # message whose literal content is certain (heredocCommit); any other heredoc stays outside.
  c="git commit -m 'feat(cart): add' -m 'Co-Authored-By: C <n@a.com>'"
  if [ "$(dhook "$c" auto "$S7")" = allow ]; then
    is "0.9.9 ready → commit with a trailer (-m -m) needs no second prompt (RC-F1 fixed)" "$(hj "$c")" '"systemMessage":"[platform-guardian] Commit without a second prompt'
    c='git commit -m "fix(cart): handle \"SAVE10\"" -m "Co-Authored-By: C <n@a.com>"'
    is "0.9.9 ready → \\\" inside the message is the delivery form, no second prompt" "$(hj "$c")" '"systemMessage":"[platform-guardian] Commit without a second prompt'
    is "0.9.9 ready → commit -m x -F file (not the delivery form) is asked" "$(hj 'git commit -m x -F msg.txt')" '"permissionDecision":"ask"'
  else
    is "0.9.7 ready → commit with a trailer (-m -m) is asked once (RC-F1)" "$(hj "$c")" '"permissionDecision":"ask"'
  fi
  c="git commit -m \"\$(cat <<'MSG'
feat(cart): add

Co-Authored-By: C <n@a.com>
MSG
)\""
  if [ -n "$DEV0910" ]; then
    is "0.9.10 ready → the plugin's guard allows the quoted heredoc commit" "$(dhook "$c" auto "$S7")" "allow"
    is "0.9.10 ready → commit with a quoted heredoc message needs no second prompt" "$(hj "$c")" '"systemMessage":"[platform-guardian] Commit without a second prompt'
  else
    is "0.9.7 ready → commit with a heredoc message is asked once (RC-F1)" "$(hj "$c")" '"permissionDecision":"ask"'
  fi
  c="git commit -m \"\$(cat <<'MSG'
feat(cart): add \$HOME

Co-Authored-By: C <n@a.com>
MSG
)\""
  is "ready → a heredoc message with \$ in it is not the delivery form, asked" "$(hj "$c")" '"permissionDecision":"ask"'
  c="git commit -m \"\$(cat <<'MSG'
feat(cart): add
MSG
)\" && git push origin feature/cart:main"
  is "ready → heredoc commit followed by a push to main → denied" "$(hj "$c")" '"permissionDecision":"deny"'
  c="git commit -m \"\$(cat <<MSG
feat(cart): add
MSG
)\""
  is "ready → unquoted heredoc delimiter (body expanded) → asked" "$(hj "$c")" '"permissionDecision":"ask"'
  # 0.9.10 Execution Blocks: the block's verification is the existing decision call (dev asks, Guardian
  # silent); its automated run and the block order are routine on both sides (guardian-integration § 13)
  c="node --no-warnings \"$S7/scripts/bug-verification.ts\" record \"feature:cart/B1\" --root \"$F\" --results \"$WORK/r.json\" --by \"dana d@x\""
  if [ -n "$DEV0910" ]; then
    is "0.9.10 block verification record: the dev plugin asks" "$(dhook "$c" auto "$S7")" "ask"
    is "0.9.10 block verification record: Guardian silent (the dev plugin asks once)" "[$(hj "$c")]" "[]"
    c="node --no-warnings \"$S7/scripts/bug-verification.ts\" automated \"feature:cart/B1\" --root \"$F\""
    is "0.9.10 block automated verification: no prompt from Guardian" "[$(hj "$c")]" "[]"
    case "$(dhook "$c" auto "$S7")" in ask|deny) bad "0.9.10 block automated verification: no prompt from the dev plugin" ;; *) ok "0.9.10 block automated verification: no prompt from the dev plugin" ;; esac
    c="node --no-warnings \"$S7/scripts/execution-blocks.ts\" order --breakdown docs/cart-task-breakdown.md --block B1"
    is "0.9.10 execution-blocks order: no prompt from Guardian" "[$(hj "$c")]" "[]"
    case "$(dhook "$c" auto "$S7")" in ask|deny) bad "0.9.10 execution-blocks order: no prompt from the dev plugin" ;; *) ok "0.9.10 execution-blocks order: no prompt from the dev plugin" ;; esac
  fi
  ready done false
  is "0.9.7 ready decision but not ready_for_pr → the push is asked" "$(hj 'git push -u origin feature/cart')" '"permissionDecision":"ask"'
  ready done true
  git -C "$F" switch -q main
  is "0.9.7 ready, but on main → the commit is denied" "$(hj 'git commit -m x')" '"permissionDecision":"deny"'
  git -C "$F" switch -q feature/cart
  printf '{"enabledPlugins":{"ono-mobile-dev-plugin@ono-plugin-marketplace":false}}' >"$WORK/claude/settings.json"
  is "0.9.7 plugin turned off → Guardian asks for the commit" "$(hj 'git commit -m x')" '"permissionDecision":"ask"'
  rm -f "$WORK/claude/settings.json"
fi

echo; echo "dev-plugin-integration ($VER): $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
