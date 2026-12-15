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
is "bug-transition apply → the employee's click" "$(hook "node $DP/scripts/bug-transition.ts apply reactivate bug:BUG-44 --root . --expect t --by dana --reason 'needed after all'")" "ask | "
is "bug-transition apply in auto mode → the employee's click" "$(hook "node $DP/scripts/bug-transition.ts apply reactivate bug:BUG-44 --expect t --by dana" auto)" "ask | "
is "bug-transition apply in bypass mode → denied" "$(hook "node $DP/scripts/bug-transition.ts apply reactivate bug:BUG-44 --expect t --by dana" bypassPermissions)" "deny | "
is "rm the lifecycle record → denied" "$(hook 'rm docs/bugs/BUG-44/bug-disposition.json')" "deny | "
wg="$(jq -cn --arg d "$F" --arg p "$F/docs/bugs/BUG-44/bug-disposition.json" '{tool_name:"Write",cwd:$d,tool_input:{file_path:$p,content:"{}"}}' | "$G/hooks/write-guard.sh")"
is "Write the lifecycle record → denied" "$wg" '"deny"'

# a record that vanished → stop, not continuation
mv "$F/docs/bugs/BUG-44/bug-disposition.json" "$WORK/rec.json"
is "record gone → session start says stop" "$(cd "$F" && "$G/scripts/resume-state.sh")" "BUG-44 · stopped"
mv "$WORK/rec.json" "$F/docs/bugs/BUG-44/bug-disposition.json"

echo; echo "dev-plugin-integration ($VER): $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
