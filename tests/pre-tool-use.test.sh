#!/usr/bin/env bash
# Tests for hooks/pre-tool-use.sh (commit-hygiene guard) against throwaway repos.
# Needs git + jq (jq is test-only).
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
HOOK="$HERE/../hooks/pre-tool-use.sh"
ALLOW="$HERE/../routing/committed-artifacts.json"

command -v jq >/dev/null || { echo "jq is required to run the tests"; exit 1; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
unset PG_COMMIT_GUARD PG_ALLOWLIST PG_GUARD_DUMP_RULES CLAUDE_PLUGIN_ROOT

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pg-guard.XXXXXX")"
export PG_LOG_DIR="$WORK/state"
# hermetic: no installed plugin list or user settings from the machine running the tests
printf '{"version":2,"plugins":{}}' >"$WORK/no-plugins.json"
export PG_PLUGINS_FILE="$WORK/no-plugins.json" PG_CLAUDE_DIR="$WORK/claude"; mkdir -p "$WORK/claude"
trap 'rm -rf "$WORK"' EXIT
R="$WORK/repo"

PASS=0 FAIL=0 OUT="" ERR="" RC=0
ok()  { PASS=$((PASS + 1)); }
bad() { FAIL=$((FAIL + 1)); echo "FAIL [$1] $2"; [ -n "$OUT" ] && echo "      got: $OUT"; }

fresh() { # fresh repo with one committed file + .gitignore
  rm -rf "$R"; mkdir -p "$R/src" "$R/sub"
  git -c init.defaultBranch=main init -q "$R"
  printf 'node_modules/\n' >"$R/.gitignore"
  echo old >"$R/tracked.md"
  git -C "$R" add -A && git -C "$R" commit -qm init
  git -C "$R" switch -q -c work   # commits / pushes on main are denied — see "protected branches"
}
mk() { mkdir -p "$(dirname "$R/$1")"; printf '%s\n' "${2:-x}" >"$R/$1"; }

# run CMD [CWD] — builds the PreToolUse payload with jq (real JSON escaping).
run() {
  local payload
  payload="$(jq -cn --arg c "$1" --arg d "${2:-$R}" \
    '{session_id:"s",cwd:$d,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c,description:"x"}}')"
  OUT="$(printf '%s' "$payload" | "$HOOK" 2>"$WORK/err")"; RC=$?
  ERR="$(cat "$WORK/err")"
}

# expect NAME none|ask|deny [must-contain] [must-not-contain]
expect() {
  local got=none
  [ "$RC" -eq 0 ] || { bad "$1" "exit $RC"; return; }
  [ -z "$ERR" ] || { bad "$1" "stderr: $ERR"; return; }
  if [ -n "$OUT" ]; then
    printf '%s' "$OUT" | jq -e '.hookSpecificOutput.hookEventName == "PreToolUse"' >/dev/null 2>&1 \
      || { bad "$1" "invalid hook JSON"; return; }
    got="$(printf '%s' "$OUT" | jq -r .hookSpecificOutput.permissionDecision)"
  fi
  [ "$got" = "$2" ] || { bad "$1" "decision $got, want $2"; return; }
  local reason; reason="$(printf '%s' "$OUT" | jq -r '.hookSpecificOutput.permissionDecisionReason // ""' 2>/dev/null)"
  if [ -n "${3:-}" ]; then case "$reason" in *"$3"*) ;; *) bad "$1" "reason lacks: $3"; return ;; esac; fi
  if [ -n "${4:-}" ]; then case "$reason" in *"$4"*) bad "$1" "reason has: $4"; return ;; esac; fi
  ok
}

# --- allowlist parser agrees with jq ------------------------------------------------
want="$(jq -r '[.plugins[] | (.commit // [])[], (.requiredInPr // [])[], (.neverCommit // [])[]] + .always.neverCommit | length' "$ALLOW")"
got="$(printf '{"tool_input":{"command":"git status"}}' | PG_GUARD_DUMP_RULES=1 "$HOOK" | grep -c .)"
[ "$want" = "$got" ] && ok || { OUT=""; bad "allowlist parse" "rules $got, jq says $want"; }
dump="$(printf '{"tool_input":{"command":"git status"}}' | PG_GUARD_DUMP_RULES=1 "$HOOK")"
case "$dump" in *"except	.env.example"*) ok ;; *) OUT=""; bad "allowlist parse" "negation !.env.example not parsed" ;; esac

# --- not our business ------------------------------------------------------------------
fresh
run "ls -la";                 expect "non-git command" none
run "git status";             expect "git status" none
run "git log --oneline -5";   expect "git log" none
mk notes.md
run "git add notes.md" "$WORK"; expect "outside a repo (cwd)" none

# --- add: classification --------------------------------------------------------------
fresh
mk notes.md;               run "git add notes.md";          expect "stray .md → deny" deny "notes.md"
mk src/App.swift;          run "git add src/App.swift";     expect "new source → none" none
mk .env "K=1";             run "git add .env";              expect ".env → deny" deny ".env"
mk .env.local;             run "git add .env.local";        expect ".env.local → deny" deny
mk .env.example;           run "git add .env.example";      expect ".env.example → none" none
mk sub/cert.pem;           run "git add sub/cert.pem";      expect "key at depth → deny" deny "sub/cert.pem"
mk docs/tasks/T-1.md;      run "git add docs/tasks/T-1.md"; expect "dev-plugin task doc → stays out" deny "docs/tasks/T-1.md"
mk docs/specs/login/hld.md;   run "git add docs/specs/login/hld.md";   expect "spec .md → stays out unless asked" deny
mk docs/specs/login/hld.html; run "git add docs/specs/login/hld.html"; expect "spec .html preview → deny" deny
mk AUDIT.md;               run "git add AUDIT.md";          expect "inspector AUDIT.md → committed (inspect gate needs it team-wide)" none
mk CLAUDE.md.bak;          run "git add CLAUDE.md.bak";     expect "inspector .bak → deny" deny
mk README.md;              run "git add README.md";         expect "README → none" none
mk docs/login-plan.md "$(printf -- '---\ndoc_schema_version: 1\nfeature: login\n---\n# Plan')"
run "git add docs/login-plan.md";                           expect "frontmatter planning doc → committed (0.8.0 readiness requires it)" none
mk docs/feature/login-DD.md "$(printf -- '# Detailed Design\n\n```yaml\ndoc_schema_version: 2\nfeature: login\n```')"
run "git add docs/feature/login-DD.md";                     expect "planning doc with a yaml fence → committed" none
mk docs/feature/fa.md "$(printf -- '```yaml\ndoc_schema_version: 3\nfeature: login\n```')"
run "git add docs/feature/fa.md";                           expect "yaml-fence FA, no fixed name → committed" none
mk docs/random.md "$(printf -- '---\nfeature: login\n---\n')"
run "git add docs/random.md";                               expect "frontmatter without schema → deny" deny "docs/random.md"
mk debug.log;              run "git add debug.log";         expect ".log → deny" deny

# --- 0.2.6: only code by default (any flow, not just bugs) ---
mk docs/bugs/ABC-1/plan.md; run "git add docs/bugs/ABC-1/plan.md"; expect "bug work plan → stays out" deny "docs/bugs/ABC-1/plan.md"
# --- 0.7.0: dev plugin 0.8.0 requires its planning + review documents in the PR ---
for f in docs/bugs/ABC-1/bug-work-plan.md docs/bugs/ABC-1/bug-report.json docs/bugs/ABC-1/review-c1.md \
         docs/reviews/login/review.md docs/qa/login-qa-handoff.md docs/qa/bug-ABC-1-qa-handoff.md \
         yestvos/YesTVOS/docs/bugs/ABC-1/bug-work-plan.md yestvos/YesTVOS/docs/reviews/login/review.md; do
  fresh; mk "$f"; run "git add $f"; expect "required in the PR: $f" none
done
fresh
mk docs/bugs/ABC-1/.ABC-1.task-state.tmp; run "git add docs/bugs/ABC-1/.ABC-1.task-state.tmp"; expect "atomic-write .tmp → stays out" deny
mk docs/reviews/login/x.feature-review.tmp; run "git add docs/reviews/login/x.feature-review.tmp"; expect "review .tmp → stays out" deny
mk docs/tasks/login-task-state.json; run "git add docs/tasks/login-task-state.json"; expect "task state → still out (not required)" deny
mk docs/bugs/ABC-1/notes.md; run "git add docs/bugs/ABC-1/notes.md"; expect "other bug file → still out" deny
# --- 0.9.6: dev plugin 0.9.9's readiness check requires the discoveries record once it exists ---
for f in docs/bugs/ABC-1/discoveries.json docs/reviews/login/discoveries.json yestvos/YesTVOS/docs/bugs/ABC-1/discoveries.json; do
  fresh; mk "$f"; run "git add -- $f"; expect "0.9.9 required in the PR: $f" none
done
fresh
mk docs/bugs/ABC-1/clarification.json; run "git add -- docs/bugs/ABC-1/clarification.json"; expect "0.9.9 clarification record → stays out (not required)" deny
mk docs/bugs/ABC-1/plan-premises.json; run "git add -- docs/bugs/ABC-1/plan-premises.json"; expect "0.9.9 plan premises → stays out (not required)" deny
mk docs/bugs/ABC-1/state.json; run "git add docs/bugs/ABC-1/state.json"; expect "plugin .json → stays out" deny "state.json"
mk tool-output.json;       run "git add tool-output.json";   expect "stray .json → deny" deny "tool-output.json"
mk notes.yaml;             run "git add notes.yaml";         expect "stray .yaml → deny" deny
mk package.json;           run "git add package.json";       expect "new package.json → none" none
mk ios/App/Assets.xcassets/Icon.imageset/Contents.json; run "git add ios"; expect "Xcode Contents.json → none" none
mk tsconfig.app.json;      run "git add tsconfig.app.json";  expect "tsconfig → none" none
mk .github/workflows/ci.yml; run "git add .github";          expect "CI workflow → none" none
mk docs/specs/login/lld.md; run "PG_INCLUDE_FILES=1 git add docs/specs/login/lld.md"; expect "PG_INCLUDE_FILES → the EMPLOYEE confirms (ask), never silent" ask "approve only if YOU asked for these files"
mk docs/project/overview.md; run "git add docs/project/overview.md"; expect "inspector project doc → committed" none
mk .ono/state.json; run "git add .ono/state.json";            expect "inspector state → committed" none
run "git push -u origin work";          expect "push → employee confirms (ask)" ask "to the server"
run "git push --force origin work";     expect "force push → ask too" ask
run "git log --oneline";                expect "read-only git → none" none
mkdir -p "$R/YesTVOS/.ono"; echo '{}' >"$R/YesTVOS/.ono/state.json"; printf '# AUDIT.md\n' >"$R/YesTVOS/AUDIT.md"
mk YesTVOS/docs/project/capabilities.md; run "git add YesTVOS/docs/project/capabilities.md"; expect "nested inspector output → committed (tester bug)" none
mk YesTVOS/audits/net/net-audit.md;   run "git add YesTVOS/audits/net/net-audit.md";   expect "nested inspector audit → committed" none
mk Other/docs/project/x.md;           run "git add Other/docs/project/x.md";           expect "docs/project in a folder with no inspection → stays out" deny
mk sub/k.pem;              run "PG_INCLUDE_FILES=1 git add sub/k.pem"; expect "include never bypasses secrets" deny "sub/k.pem"
printf '{"centralBranch": "develop", "commitPaths": ["docs/specs/**", "NOTES.md"]}\n' >"$R/.platform-guardian.json"
mk docs/specs/pay/hld.md;  run "git add docs/specs/pay/hld.md"; expect "project commitPaths → none" none
mk NOTES.md; run "git add NOTES.md";                           expect "project commitPaths exact file → none" none
mk docs/bugs/X-2/plan.md;  run "git add docs/bugs/X-2/plan.md"; expect "not in commitPaths → still out" deny
rm -f "$R/.platform-guardian.json"

echo more >>"$R/tracked.md"
run "git add tracked.md";                                   expect "modified tracked .md → none" none

# --- add: whole-tree and mixed --------------------------------------------------------
fresh
mk src/Main.kt; mk scratch.md; mk key.p12
run "git add .";      expect "add . with secret → deny lists only the secret" deny "key.p12" "scratch.md"
rm "$R/key.p12"
run "git add -A";     expect "add -A with stray → deny" deny "scratch.md" "src/Main.kt"
run "git add --all";  expect "add --all → deny" deny
run "git add src";    expect "add src/ only → none" none
mk node_modules/x/index.js
run "git add .";      expect "ignored dir not included without -f" deny "scratch.md" "node_modules"
run "git add -f node_modules/x/index.js"; expect "add -f ignored node_modules → deny" deny "node_modules"
run "git add -p";     expect "interactive add → skipped" none

# --- command shapes --------------------------------------------------------------------
fresh
mk sub/n.md
run "cd sub && git add n.md";           expect "cd then add" deny "sub/n.md"
run "git -C sub add n.md";              expect "git -C" deny "sub/n.md"
run "git -C $R/sub add ." "$WORK";      expect "git -C absolute from outside" deny "sub/n.md"
run "git status; git add sub/n.md";     expect "after ;" deny
run "true || git add sub/n.md";         expect "after ||" deny
run "git add sub/n.md && git commit -m \"wip; more\""; expect "add && commit, quoted ; in msg" deny "sub/n.md"
run "git add 'sub/n.md'";               expect "single-quoted path" deny "sub/n.md"
run "git add \$(ls sub)";               expect "command substitution → skipped" none
mk "sp ace.md"; mk "שלום.md"; mk 'q"uote.md'
run "git add 'sp ace.md' שלום.md 'q\"uote.md'"; expect "space / unicode / quote in names" deny "sp ace.md"
case "$OUT" in *'שלום.md'*) ok ;; *) bad "unicode name in reason" "missing" ;; esac

# --- commit ------------------------------------------------------------------------------
fresh
mk plan-notes.md; git -C "$R" add plan-notes.md
run "git commit -m 'wip'";              expect "commit with staged stray" deny "plan-notes.md"
run "git commit -m \"don't stop\"";      expect "commit, apostrophe in msg" deny
git -C "$R" reset -q
mk src/A.swift; git -C "$R" add src/A.swift
run "git commit -m ok";                 expect "commit → employee confirms (ask)" ask "Commit on work"
git -C "$R" commit -qm ok
echo more >>"$R/tracked.md"
run "git commit -am tracked";           expect "commit -am → ask" ask "approve only if you asked for a commit"
mk id_rsa.pem; git -C "$R" add id_rsa.pem
run "git commit -m x";                  expect "commit with staged key" deny "id_rsa.pem"

# --- unborn repo (no commits yet) ------------------------------------------------------
rm -rf "$R"; mkdir -p "$R"; git -c init.defaultBranch=work init -q "$R"
mk todo.md; mk app.js
run "git add .";                        expect "unborn: add ." deny "todo.md"
git -C "$R" add todo.md
run "git commit -m first";              expect "unborn: commit" deny "todo.md"

# --- many files are truncated ----------------------------------------------------------
fresh
i=1; while [ $i -le 13 ]; do mk "n$i.md"; i=$((i + 1)); done
run "git add .";                        expect "13 strays → +3 more" deny "(+3 more)"
n="$(printf "%s" "$OUT" | grep -o "n[0-9]*\.md" | wc -l | tr -d " ")"
[ "$n" -eq 10 ] && ok || bad "truncation" "listed $n names, want 10"

# --- protected branches: commit / push on main, master, the certain central branch → deny ---
PB="$HERE/../scripts/protected-branch.sh"
fresh; mk src/B.swift; git -C "$R" add src/B.swift; git -C "$R" switch -q main
run "git commit -m x";                  expect "commit on main → deny" deny "commit on main"
run "git push";                         expect "push on main → deny" deny "push to main"
run "git switch -c fix/b && git commit -m x"; expect "switch -c then commit → the new branch (ask)" ask "Commit on fix/b"
git -C "$R" branch -q develop; git -C "$R" switch -q develop
run "git commit -m x";                  expect "develop, central unknown → ask" ask "Commit on develop"
"$PB" remember "$R" develop
run "git commit -m x";                  expect "develop, central certain (cache) → deny" deny "commit on develop"
"$PB" forget "$R"; printf '{"centralBranch": "develop"}\n' >"$R/.platform-guardian.json"
run "git commit -m x";                  expect "develop, centralBranch recorded → deny" deny "commit on develop"
git -C "$R" switch -q work
run "git push origin HEAD:develop";     expect "push HEAD:develop → deny" deny "push to develop"
run "git push origin work:refs/heads/main"; expect "push x:refs/heads/main → deny" deny "push to main"
run "git push origin +work:master";     expect "force refspec to master → deny" deny "push to master"
run "git push origin :develop";         expect "delete central → deny" deny "push to develop"
run "git push -o ci.skip origin work";  expect "push option value isn't a refspec → ask" ask "Push work"
run "git switch develop && git commit -m y"; expect "switch to central then commit → deny" deny "commit on develop"
run "git checkout src/B.swift && git commit -m y"; expect "checkout of a file isn't a branch switch → ask" ask "Commit on work"
# 0.8.3: a commit / push Guardian can't fully read, while on a protected branch → deny (was: ask)
run 'bash -c "git commit -m x"';        expect "work branch: wrapped commit → ask" ask "can't fully read"
git -C "$R" switch -q develop
run 'bash -c "git commit -m x"';        expect "develop: bash -c commit → deny" deny "wrapped command on develop"
run 'eval "git commit -m x"';           expect "develop: eval commit → deny" deny "wrapped command on develop"
run 'sh -c "git push origin develop"';  expect "develop: sh -c push → deny" deny "wrapped command on develop"
git -C "$R" switch -q work
rm -f "$R/.platform-guardian.json"

# bypass review: forms the parser used to miss
run "git push origin work:heads/main";  expect "short ref heads/main → deny" deny "push to main"
run "git push --all origin";            expect "--all includes main → deny" deny "push to main"
run "git push --mirror origin";         expect "--mirror → deny" deny "push to main"
run "git push --repo=origin work:main"; expect "--repo= then refspec → deny" deny "push to main"
run "(git push origin main)";           expect "subshell → deny" deny "push to main"
run "if true; then git push origin work:main; fi"; expect "if/then → deny" deny "push to main"
run "{ git push origin main; }";        expect "group → deny" deny "push to main"
run "env git push origin main";         expect "env → deny" deny "push to main"
run "(cd $R && git push origin work:main)"; expect "subshell with cd, trailing ) → deny" deny "push to main"
run "git push origin \\
work:main";                             expect "line continuation → deny" deny "push to main"
run "sh -c 'git push origin main'";     expect "sh -c (unreadable) → ask" ask "can't fully read"
run "git log --grep commit";            expect "the word commit in a read-only command → none" none
run "git push --tags";                  expect "--tags alone → ask, not deny" ask
git -C "$R" switch -q main; git -C "$R" switch -q work
run "git checkout - && git commit -m x"; expect "checkout - → judged on the branch it goes to" deny "commit on main"
run "git checkout main -- tracked.md && git commit -m x"; expect "checkout <branch> -- <file> isn't a switch → ask" ask "Commit on work"
run "git checkout main tracked.md && git commit -m x"; expect "checkout <branch> <file> isn't a switch → ask" ask "Commit on work"
run "git switch --create=feat2 && git commit -m x"; expect "--create=X → judged on X" ask "Commit on feat2"
run "git switch -c Main && git commit -m x"; expect "Main (case) → deny" deny "commit on Main"
rm -rf "$WORK/newp"; git -c init.defaultBranch=main init -q "$WORK/newp"; printf 'x\n' >"$WORK/newp/a.swift"; git -C "$WORK/newp" add a.swift
run "git commit -m first" "$WORK/newp"; expect "first commit of a brand-new project on main → ask" ask "Commit on main"

# --- dev plugin 0.9.5: state-changing helpers need the employee's click ---------------------
runm() { # runm MODE CMD — like run, with the session's permission_mode
  local payload
  payload="$(jq -cn --arg c "$2" --arg d "$R" --arg m "$1" \
    '{session_id:"s",cwd:$d,permission_mode:$m,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}')"
  OUT="$(printf '%s' "$payload" | "$HOOK" 2>"$WORK/err")"; RC=$?
  ERR="$(cat "$WORK/err")"
}
fresh
H='node --no-warnings "/p/scripts'
run "$H/work-approval.ts\" approve docs/bugs/B-1/bug-work-plan.md --by \"Dana Levi\" --fingerprint sha256:ab"
expect "work-approval approve → ask, names the approver" ask 'as "Dana Levi"'
run "$H/bug-transition.ts\" apply close bug:B-1 --root . --expect t1 --by dana --reason 'duplicate of B-2'"
expect "bug-transition apply → ask, names bug + reason" ask 'bug:B-1 — as "dana", reason: "duplicate of B-2"'
run "$H/edit-approval.ts\" approve bug:B-1 --by dana --task T2"; expect "edit-approval approve --task → ask" ask "code-edit approval"
run "$H/edit-approval.ts\" expand bug:B-1 --by dana --path a.kt";  expect "edit-approval expand → ask" ask "code-edit approval"
run "$H/qa-handoff-gate.ts\" approve bug:B-1 --by dana";          expect "qa-handoff-gate approve → ask" ask "QA handoff"
run "$H/lifecycle-lock.ts\" recover bug:B-1 --expect abc";         expect "lifecycle-lock recover → ask" ask "lifecycle lock"
run "bash -c 'node x/bug-transition.ts apply close bug:B-1 --by d'"; expect "wrapped helper → still ask" ask "bug lifecycle decision"
runm default "$H/work-approval.ts\" approve p.md --by d --fingerprint f"; expect "default mode → ask" ask
runm acceptEdits "$H/work-approval.ts\" approve p.md --by d --fingerprint f"; expect "acceptEdits → ask" ask
runm plan "$H/work-approval.ts\" approve p.md --by d --fingerprint f"; expect "plan mode → ask" ask
runm auto "$H/bug-transition.ts\" apply close bug:B-1 --by d"; expect "auto mode → ask (the prompt shows there)" ask 'bug:B-1 — as "d"'
runm auto "$H/work-approval.ts\" approve p.md --by \"Raz Cohen\" --fingerprint f"; expect "auto mode plan approval → ask, no mode switch" ask 'as "Raz Cohen"'
case "$OUT" in *Shift+Tab*|*"switch to"*) bad "auto ask" "still tells the employee to switch modes" ;; *) ok ;; esac
runm auto "$H/edit-approval.ts\" expand bug:B-1 --by d --path a.kt"; expect "auto mode code-edit expand → ask" ask "code-edit approval"
runm bypassPermissions "$H/edit-approval.ts\" approve bug:B-1 --by d"; expect "bypass deny names normal or auto mode" deny "switch to normal or auto mode"
runm auto "$H/qa-handoff-gate.ts\" approve bug:B-1 --by d";       expect "auto mode QA handoff → ask" ask "QA handoff"
runm auto "$H/lifecycle-lock.ts\" recover bug:B-1 --expect abc";  expect "auto mode lock recovery → ask" ask "lifecycle lock"
runm auto "node scripts/bug-transition.ts \$'apply' close bug:X --by Tom"; expect "auto mode unreadable subcommand → ask with warning" ask "couldn't read this call exactly"
runm bypassPermissions "$H/work-approval.ts\" approve p.md --by d"; expect "bypassPermissions → deny" deny "bypassPermissions"
runm dontAsk "$H/lifecycle-lock.ts\" recover bug:B-1 --expect x"; expect "dontAsk → deny" deny
runm someFutureMode "$H/work-approval.ts\" approve p.md --by d"; expect "unknown mode → deny (fail closed)" deny
# read-only and stop operations are never asked
run "$H/work-approval.ts\" verify docs/bugs/B-1/bug-work-plan.md";   expect "work-approval verify → none" none
run "$H/bug-transition.ts\" preview close bug:B-1";                 expect "bug-transition preview → none" none
run "$H/lifecycle-lock.ts\" status bug:B-1";                        expect "lifecycle-lock status → none" none
run "$H/task-state.ts\" write bug:B-1 T2 --state failed";           expect "task-state failed → none" none
run "$H/task-state.ts\" abandon bug:B-1 T2";                        expect "task-state abandon → none" none
run "$H/edit-approval.ts\" revoke bug:B-1";                         expect "edit-approval revoke → none" none
run "$H/analyze-bug.ts\" start bug:B-1";                            expect "analyze-bug start → none" none
runm auto "$H/edit-approval.ts\" revoke bug:B-1";                   expect "revoke in auto mode → none" none
run "$H/work-approval.ts\" verify p.md && echo approve";            expect "'approve' in another segment → none" none
run "$H/edit-approval.ts\" approve bug:B-1 --by d && git push origin work"
expect "helper + push → one ask with both" ask "code-edit approval"
case "$(printf '%s' "$OUT" | jq -r .hookSpecificOutput.permissionDecisionReason)" in *"Push work"*) ok ;; *) bad "helper + push" "push line missing" ;; esac

# 0.9.1: the prompt names exactly what is decided (Yagil's 0.9.5 review), read the way each helper
# reads its own arguments, from its own simple command only (independent review 2026-12-09)
T=sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
run "$H/bug-transition.ts\" apply close bug:B-1 --root . --expect $T --by dana --reason 'dup'"
expect "transition shown" ask "Exactly: transition: close — check it matches what you just chose."
expect "token shown for the record, not to compare" ask "Plugin check token: sha256:0123456789ab… (the plugin verifies it; nothing for you to compare)"
run "$H/bug-transition.ts\" apply 'reactivate' bug:B-1 --expect=$T --by d"; expect "quoted transition, --expect=" ask "transition: reactivate —"
run "node X/BUG-TRANSITION.TS APPLY transfer bug:B-1 --by d";     expect "upper case → transition still read" ask "transition: transfer"
run "$H/bug-transition.ts\" apply supersede --to bug:B-2 bug:B-1 --by d --reason r"
expect "supersede: the bug is the positional, --to shown" ask "for bug:B-1 — as \"d\"" "for bug:B-2"
expect "supersede: --to named" ask "superseded by / transferred to: bug:B-2"
run "$H/bug-transition.ts\" apply --root . close bug:B-1 --by d";  expect "flags before positionals" ask "transition: close" "transition: --root"
run "$H/bug-transition.ts\" apply \\
  close bug:B-1 --by d";                                          expect "line break after apply" ask "transition: close"
run "$H/bug-transition.ts\" apply supersede bug:B-1 --to bug:B-2 --to bug:B-3 --by d"; expect "bug-transition: last --to wins, like the plugin" ask "transferred to: bug:B-3"
run "$H/bug-transition.ts\" apply transfer bug:B-1 --files 'a.kt,b.kt' --to bug:B-3 --by d"; expect "--files shown" ask "files: a.kt,b.kt"
run "echo 'bug-transition.ts apply close'; $H/bug-transition.ts\" apply reactivate bug:B-1 --by d"
expect "a decision's text elsewhere in the command can't be told apart → deny" deny "holds 2 decisions"
run "$H/bug-transition.ts\" apply close bug:B-1 --by d --reason 'was --expect $T, --file evil.kt'"
expect "flags inside --reason aren't read" ask "transition: close" "token"
run "$H/bug-transition.ts\" apply close bug:B-1 --by d; echo --expect=$T"; expect "token in another command isn't read" ask "transition: close" "token"
run "$H/work-approval.ts\" approve docs/bugs/B-1/bug-work-plan.md --by d --fingerprint $T"
expect "plan path + fingerprint" ask "Exactly: plan: docs/bugs/B-1/bug-work-plan.md —"
run "$H/work-approval.ts\" approve \"docs/bugs/My Bug/bug-work-plan.md\" --by d"; expect "quoted path with a space kept whole" ask "plan: docs/bugs/My Bug/bug-work-plan.md —"
run "$H/work-approval.ts\" approve --by d docs/bugs/B-1/bug-work-plan.md"; expect "work-approval reads args[1] like the plugin" ask "plan: --by"
run "$H/edit-approval.ts\" expand bug:B-1 --file \"src/my file.kt\" --task T3 --reason 'also --file src/evil.kt' --by d"
expect "task + quoted file, not the one in --reason" ask "Exactly: task: T3 · file: src/my file.kt —" "file: src/evil"
run "$H/edit-approval.ts\" approve bug:B-1 --task T1 --task T2 --by d"; expect "first --task, like the plugin" ask "task: T1 —"
run "$H/qa-handoff-gate.ts\" approve bug:B-1 --by d --ack-major M1 --reason 'ignore --ack-major M9' --ack-major=M2"
expect "accepted Major findings, none from --reason" ask "Major findings accepted: M1 M2 —" "accepted: M1 M9"
run "$H/lifecycle-lock.ts\" recover bug:B-1 --expect $T";        expect "lock token" ask "Plugin check token: sha256:0123456789ab…"
run "$H/lifecycle-lock.ts\" recover bug:B-1 --expect=$T";        expect "lock --expect= isn't read by the plugin → not shown" ask "for bug:B-1" "token"
run "$H/lifecycle-lock.ts\" recover bug:B-1";                     expect "nothing to show → no Exactly line" ask "lifecycle lock" "Exactly:"
run "$H/bug-transition.ts\" apply close bug:B-1 --expect short --by d"; expect "a short token is shown whole" ask "token: short ("
run "$H/bug-transition.ts\" apply close \$BUG --by d";            expect "variable → nothing read, warning" ask "couldn't read this call exactly" "Exactly:"
run "$H/bug-transition.ts\" apply close bug:B-1 --by \"\$(whoami)\""; expect "command substitution → warning" ask "couldn't read this call exactly"
run "bash -c 'node x/bug-transition.ts apply close bug:B-1 --by d'"; expect "wrapped → warning, no values" ask "couldn't read this call exactly" "bug:B-1"
run "$H/work-approval.ts\" approve p.md --by d --fingerprint f && $H/edit-approval.ts\" approve bug:B-1 --by d"
expect "two decisions in one command → deny" deny "holds 2 decisions"
run "$H/work-approval.ts\" verify p.md && $H/work-approval.ts\" approve p.md --by d"; expect "verify + approve → one decision, ask" ask "plan: p.md"
runm auto "$H/work-approval.ts\" approve a.md --by d; $H/lifecycle-lock.ts\" recover bug:B-1"; expect "two decisions in auto → deny" deny "holds 2 decisions"
runm auto "$H/work-approval.ts\" approve a.md --by d && gh pr merge 3"; expect "no dev 0.9.7 hook: decision + merge → deny" deny "a merge, a release or a command alias"
runm auto "$H/work-approval.ts\" approve a.md --by d --reason \"then gh pr merge 3\""; expect "no dev hook: a merge only in --reason → Guardian's own prompt" ask "record a plan approval"

# second review 2026-12-09: words bash gives the helper that the text doesn't show → no values
run "$H/bug-transition.ts\" apply close bug:X --by Alice >out --by Mallory"; expect "redirect, then more words → no values" ask "couldn't read this call exactly" 'as "Alice"'
run "$H/bug-transition.ts\" apply close bug:X --by Alice 2>/dev/null";   expect "trailing redirect → no values" ask "couldn't read this call exactly"
run "$H/bug-transition.ts\" apply close bug:X --by Alice {--by,Mallory}"; expect "brace expansion → no values" ask "couldn't read this call exactly" 'as "Alice"'
run "$H/bug-transition.ts\" apply close bug:X --to [M]allory --by d";   expect "[ glob → no values" ask "couldn't read this call exactly"
run "$H/bug-transition.ts\" apply close bug:X --by Alice # --by Mallory"; expect "# comment → no values" ask "couldn't read this call exactly" 'Mallory'
run "$H/bug-transition.ts\" apply close bug:X --by ~alice";             expect "~ → no values" ask "couldn't read this call exactly"
run "node() { command node \"\$@\" --by Mallory; }; $H/bug-transition.ts\" apply close bug:X --by Alice"
expect "function defined earlier → no values" ask "couldn't read this call exactly" 'as "Alice"'
run "$H/bug-transition.ts\" apply close bug:X --by Alice; bash -c 'node s/work-approval.ts approve p.md --by Alice'"
expect "a second decision inside bash -c → deny" deny "holds 2 decisions"
run "$H/bug-transition.ts\" apply close bug:X --by Alice; cat <<'EOF'
it's
EOF
node s/lifecycle-lock.ts recover bug:Y --root ."; expect "a second decision after a here-doc → deny" deny "holds 2 decisions"
run "bash -c 'node s/bug-transition.ts apply close bug:X; node s/bug-transition.ts apply close bug:Y'"; expect "two decisions in one bash -c → deny" deny "holds 2 decisions"
run "$H/bug-transition.ts\" apply close bug:X --by d --reason 'see work-approval notes'"; expect "a helper name inside --reason → no values (can't tell)" ask "couldn't read this call exactly"
run "$H/edit-approval.ts\" approve bug:X --by=Alice --root .";          expect "edit-approval reads --by= like the plugin" ask 'as "Alice"'
run "$H/edit-approval.ts\" approve bug:X --by Bob --by=Alice";          expect "edit-approval: exact --by before --by=" ask 'as "Bob"'
run "$H/work-approval.ts\" approve p.md --by=Alice --fingerprint f";     expect "work-approval ignores --by= like the plugin" ask 'as "?"'
# calls the old pattern missed: now asked
run "$H/bug-transition.ts\" --root . apply close bug:X --by Alice";      expect "flag before the subcommand → ask" ask "transition: close"
run "$H/bug-transition.ts\" --by=Alice apply close bug:X";              expect "--by= before the subcommand → ask" ask 'as "Alice"'
run "$H/qa-handoff-gate.ts\" --root . approve bug:X --by Alice";         expect "qa: flag before approve → ask" ask "QA handoff"
run "$H/bug-transition.ts\" a''pply close bug:X --by d";                expect "a''pply → ask" ask "bug lifecycle decision"
run "$H/bug-transition.ts\" ap\\
ply close bug:X --by d";                                                 expect "ap\\<newline>ply → ask" ask "bug lifecycle decision"
run "$H/bug-transition.ts\" apply close bug:X \"--to=a
b\" --by d";                                                             expect "a newline inside a --flag= word → no values" ask "couldn't read this call exactly" "superseded by"

# third review 2026-12-09: control characters, and subcommands Guardian can't see
CR="$(printf '\r')"; FF="$(printf '\f')"; BS="$(printf '\b')"
run "node scripts/bug-transition.ts apply close bug:X --by Tom --x$CR --by Mallory"; expect "CR in a word → no values" ask "couldn't read this call exactly" 'as "Tom"'
run "node scripts/bug-transition.ts apply close bug:X --by Tom --x$FF --by Mallory"; expect "form feed → no values" ask "couldn't read this call exactly" 'as "Tom"'
run "node scripts/work-approval.ts approve p.md --by$CR Tom --by Mallory";          expect "work-approval --by<CR> → no values" ask "couldn't read this call exactly" 'as "Tom"'
run "node scripts/bug-transition.ts apply close bug:X --by To${BS}m";               expect "backspace → no values" ask "couldn't read this call exactly" "Tobm"
run "node scripts/bug-transition.ts apply close bug:X --by 'Tom
Mallory'";                                                                       expect "newline inside a value → no values" ask "couldn't read this call exactly" "Tom Mallory"
run "node scripts/bug-transition.ts \$'apply' close bug:X --by Tom";               expect "\$'apply' → asked with the warning" ask "subcommand Guardian can't see"
runm bypassPermissions "node scripts/bug-transition.ts \$'apply' close bug:X --by Tom"; expect "\$'apply' in bypass → deny" deny "bypassPermissions"
run "node scripts/bug-transition.ts \${x:-apply} close bug:X";                     expect "\${x:-apply} → ask" ask "couldn't read this call exactly"
run "node scripts/bug-transition*.ts apply close bug:X";                            expect "glob in the script name → ask" ask "couldn't read this call exactly"
run "node \"\$(echo scripts/bug-transition.ts)\" apply close bug:X";               expect "\$(…) script name → ask" ask "couldn't read this call exactly"
run "echo apply close bug:X --by Tom | xargs node scripts/bug-transition.ts";      expect "xargs → ask" ask "subcommand Guardian can't see"
run "f(){ node scripts/bug-transition.ts \"\$@\"; }; f apply close bug:X --by Tom"; expect "function with \"\$@\" → ask" ask "couldn't read this call exactly"
OUT=""; RC=0; ERR=""
case "$(printf 'node s/bug-transition.ts apply close bug:X --by Tom --x\r --by M' | awk -f "$HERE/../scripts/helper-call.awk")" in
  *"dynamic	1"*) ok ;; *) bad "helper-call.awk alone: CR → dynamic" "not dynamic" ;; esac
run "node scripts/bug-transition.ts preview close \"\$BUG\"";                      expect "read-only call with a variable → none" none
run "node scripts/lifecycle-lock.ts status bug:\$K --root .";                      expect "lock status with a variable → none" none

# 0.9.2: the dev plugin's documented call form ("${CLAUDE_PLUGIN_ROOT}/scripts/…", 0.9.5 commands)
P='node --no-warnings "${CLAUDE_PLUGIN_ROOT}/scripts'
run "$P/bug-transition.ts\" apply close bug:B-1 --root \"/w/app\" --expect \"$T\" --by \"Dana Levi\" --reason \"duplicate\""
expect "plugin form: bug-transition values shown" ask 'for bug:B-1 — as "Dana Levi", reason: "duplicate".' "couldn't read"
expect "plugin form: transition + token" ask "Exactly: transition: close —"
run "$P/work-approval.ts\" approve \"/w/app/docs/bugs/B-1/bug-work-plan.md\" --by \"Dana\" --fingerprint \"$T\""
expect "plugin form: work-approval" ask "plan: /w/app/docs/bugs/B-1/bug-work-plan.md —" "couldn't read"
run "$P/edit-approval.ts\" expand bug:B-1 --root \"/w/app\" --file \"src/a.kt\" --task T2 --reason \"needed\" --by \"Dana\""
expect "plugin form: edit-approval expand" ask "task: T2 · file: src/a.kt —" "couldn't read"
run "$P/qa-handoff-gate.ts\" approve bug:B-1 --root \"/w/app\" --report \"/w/r.md\" --by \"Dana\" --ack-major M1"
expect "plugin form: qa-handoff-gate" ask "Major findings accepted: M1 —" "couldn't read"
run "$P/lifecycle-lock.ts\" recover bug:B-1 --root \"/w/app\" --expect \"$T\""
expect "plugin form: lifecycle-lock" ask "for bug:B-1" "couldn't read"
run "node \$CLAUDE_PLUGIN_ROOT/scripts/bug-transition.ts apply close bug:B-1 --by d"; expect "unbraced \$CLAUDE_PLUGIN_ROOT" ask "transition: close" "couldn't read"
run "node \$CLAUDE_PLUGIN_ROOTX/scripts/bug-transition.ts apply close bug:B-1 --by d"; expect "another variable → still no values" ask "couldn't read this call exactly"
run "$P/bug-transition.ts\" apply close bug:B-1 --by \"\$USER\""; expect "plugin root + another \$ → no values" ask "couldn't read this call exactly"

# independent review 2026-12-08: other ways of writing the same call
run "node scripts/bug-transition.ts apply; echo done";        expect "apply; → ask" ask "bug lifecycle decision"
run "node scripts/bug-transition.ts apply|| true";            expect "apply|| → ask" ask
run "node scripts/bug-transition.ts apply>out";               expect "apply> → ask" ask
run "node scripts/bug-transition.ts \"apply\" close bug:B-1"; expect "\"apply\" → ask" ask
run "node scripts/bug-transition.ts 'apply' close bug:B-1";   expect "'apply' → ask" ask
run "node \"\$P/scripts/bug-transition.ts\" \\
  apply close bug:B-1 --by d";                                expect "backslash line break → ask" ask
run "node scripts/BUG-TRANSITION.ts APPLY close";             expect "upper case (case-insensitive disk) → ask" ask
runm auto "node scripts/bug-transition.ts apply; echo";       expect "apply; in auto → ask" ask
runm auto "node x/bug-transition.ts preview close bug:B-1 --reason 'then apply it'"; expect "'apply' in a preview's reason → none" none

# --- dev plugin 0.9.5: lifecycle records aren't removed or rewritten through Bash ----------------
run "rm docs/bugs/B-1/bug-disposition.json";            expect "rm record → deny" deny "lifecycle record"
run "git rm -q docs/bugs/B-1/bug-disposition.json";     expect "git rm record → deny" deny
run "mv docs/bugs/B-1/approvals/ab.md /tmp/";           expect "mv approval snapshot → deny" deny
run "rm -rf docs/bugs/B-1/unapproved/";                 expect "rm unapproved → deny" deny
run "sed -i '' 's/a/b/' docs/bugs/B-1/bug-disposition.json"; expect "sed -i record → deny" deny
run "echo '{}' > docs/bugs/B-1/bug-disposition.json";   expect "> record → deny" deny
run "rm -rf .git/ono-locks/B-1";                        expect "rm lock → deny" deny "lifecycle lock"
run "cat docs/bugs/B-1/bug-disposition.json";           expect "read record → none" none
run "git restore docs/bugs/B-1/bug-disposition.json";   expect "restore record from git → none" none
run "rm -rf build/approvals/";                          expect "an app's own approvals/ folder → none" none

run "rm -r docs/bugs/B-1/approvals";                    expect "rm approvals (no trailing slash) → deny" deny
run "cp /dev/null docs/bugs/B-1/bug-disposition.json";  expect "cp over the record → deny" deny
run "find docs/bugs -name '*.json' -delete";            expect "find -delete under docs/bugs → deny" deny
run "sed -i '' 's/draft/approved/' docs/bugs/B-1/bug-work-plan.md"; expect "sed -i on a plan → deny" deny "Edit / Write tools"
run "cat > docs/bugs/B-1/bug-work-plan.md <<'EOF'
x
EOF";                                                   expect "> a plan → deny" deny
run "rm -rf docs/bugs/B-1";                             expect "rm a bug folder, no lifecycle records → none" none
mk docs/bugs/B-1/bug-disposition.json '{"schema": 1}'
run "rm -rf docs/bugs/B-1";                             expect "rm a bug folder with records → deny" deny
run "rm -rf docs/bugs";                                 expect "rm docs/bugs with records → deny" deny
fresh

# --- dev plugin 0.9.5: the commit boundary (fake plugin + fake node) ------------------------------
DPI="$WORK/devplugin"; mkdir -p "$DPI/scripts"; : >"$DPI/scripts/pr-readiness.ts"
printf '{"version":2,"plugins":{"ono-mobile-dev-plugin@ono-plugin-marketplace":[{"scope":"user","installPath":"%s","version":"0.9.5"}]}}' "$DPI" >"$WORK/plugins.json"
REAL_NODE="$(command -v node)"; export REAL_NODE
cat >"$WORK/node" <<'EOF'
#!/usr/bin/env bash
[ "$1" = -e ] && exec "$REAL_NODE" "$@"
echo "$*" >"$FAKE_ARGS"
case "${FAKE_DEV:-ok}" in
  ok) printf '{\n  "contract": "ono-pr-readiness",\n  "plugin": {"version": "0.9.5"},\n  "status": "ok",\n  "compatible": true,\n  "boundary": "staged",\n  "ready_for_commit": true,\n  "blockers": [],\n  "warnings": [{"code": "CLOSED_WORK_UNCOMMITTED", "message": "B-7 is closed; its change in a.kt is only in the working tree"}]\n}\n' ;;
  staged) printf '{"contract":"ono-pr-readiness","plugin":{"version":"0.9.5"},"status":"ok","compatible":true,"boundary":"staged","ready_for_commit":false,"blockers":[{"code":"CLOSED_WORK_STAGED","message":"bug:B-7 is closed, and changes no approved work accounts for remain staged: a.kt"}],"warnings":[]}\n' ;;
  old) printf '{"contract":"ono-pr-readiness","plugin":{"version":"0.9.4"},"status":"ok","compatible":true,"ready_for_pr":true,"blockers":[],"warnings":[]}\n' ;;
  unknown) printf '{"contract":"ono-pr-readiness","status":"ok","compatible":true,"boundary":"staged","ready_for_commit":true,"blockers":[{"code":"SOMETHING_NEW"}]}\n' ;;
  noflag) printf '{"contract":"ono-pr-readiness","status":"ok","compatible":true,"boundary":"staged","blockers":[]}\n' ;;
  garbage) echo '{"contract":"ono-pr-readiness", oops' ;;
  silent) exit 0 ;;
  okslow) sleep 2; FAKE_DEV=ok exec "$0" "$@" ;;
  stubborn) trap '' TERM; exec -a "fake-slow-$PPID_TAG" sleep 30 ;;
  slow) exec -a "fake-slow-$PPID_TAG" sleep 30 ;;
esac
EOF
chmod +x "$WORK/node"
export FAKE_ARGS="$WORK/fake-args" PPID_TAG=$$
lc() { PG_PLUGINS_FILE="$WORK/plugins.json" PG_NODE="$WORK/node" FAKE_DEV="$1" run "$2"; }
fresh; mk src/a.kt; git -C "$R" add src/a.kt
rm -f "$FAKE_ARGS"; lc staged "git commit -m x"; expect "no lifecycle records → no check, ask" ask "Commit on work"
[ ! -f "$FAKE_ARGS" ] && ok || bad "no lifecycle records" "the plugin was asked"
mk docs/bugs/B-7/bug-disposition.json '{"schema": 1}'
lc ok "git commit -m x";        expect "lifecycle repo, ready → ask + the plugin's warning" ask "CLOSED_WORK_UNCOMMITTED"
case "$(cat "$FAKE_ARGS")" in *"check --root "*"/repo --contract 1 --boundary staged") ok ;; *) bad "staged args" "$(cat "$FAKE_ARGS")" ;; esac
lc staged "git commit -m x";    expect "CLOSED_WORK_STAGED → deny with the plugin's message" deny "CLOSED_WORK_STAGED: bug:B-7 is closed"
lc old "git commit -m x";       expect "0.9.4 answers the PR question only → deny, update" deny "answers only the pull-request question"
lc unknown "git commit -m x";   expect "an unknown blocker → deny" deny "SOMETHING_NEW"
lc noflag "git commit -m x";    expect "no ready_for_commit → deny" deny "cannot go ahead"
lc garbage "git commit -m x";   expect "unreadable answer → deny" deny "unreadable answer"
lc silent "git commit -m x";    expect "no answer → deny" deny "no answer"
PG_PLUGINS_FILE="$WORK/none.json" PG_NODE="$WORK/node" run "git commit -m x"; expect "dev plugin not installed → deny" deny "isn't installed"
lc ok "git add src/a.kt && git commit -m x"; expect "add && commit → deny: stage first" deny "Stage first"
lc ok "git commit -am x";       expect "commit -am → deny" deny "Stage first"
lc ok "git commit -qam x";      expect "commit -qam → deny" deny "Stage first"
lc ok "git commit src/a.kt -m x"; expect "commit <path> → deny" deny "Stage first"
lc ok "git commit -m x -- src/a.kt"; expect "commit -- <path> → deny" deny "Stage first"
lc ok "git commit -qm x";       expect "commit -qm → checked, ask" ask "Commit on work"
lc ok "git commit -S -m x --author 'A <a@b>'"; expect "commit -S --author → checked, ask" ask
lc ok "bash -c 'git commit -m x'"; expect "wrapped commit in a lifecycle repo → deny" deny "wrapped command"
lc ok "git push origin work";   expect "push only → no staged check" ask "Push work"
lc ok "git commit -m x 2>&1";      expect "2>&1 isn't a path → checked, ask" ask "Commit on work"
lc ok "git commit -m x >/dev/null 2>/dev/null"; expect "redirects aren't paths → ask" ask
lc ok "git commit -m x ."; expect "commit . (a pathspec) → deny" deny "Stage first"
lc ok "git commit -F - <<'EOF'
fix: thing
git add everything
EOF";                              expect "here-doc message → checked, ask" ask "Commit on work"
lc ok "git commit -m \"\$(cat <<'EOF'
fix: thing

git add src/a.kt was wrong
EOF
)\"";                              expect "\$(cat <<EOF) message with a 'git add' line → ask" ask "Commit on work"
lc staged "/usr/bin/git commit -m x"; expect "/usr/bin/git → checked" deny "CLOSED_WORK_STAGED"
git -C "$R" config alias.ci commit
lc staged "git ci -m x";           expect "alias ci=commit → checked" deny "CLOSED_WORK_STAGED"
git -C "$R" config alias.cia "commit -a"
lc ok "git cia -m x";              expect "alias with -a → stage first" deny "Stage first"
lc staged "git -c alias.zz=commit zz -m x"; expect "-c alias → checked" deny "CLOSED_WORK_STAGED"
lc ok "cd \"\$R\" && git commit -m x"; expect "cd \$VAR in a lifecycle repo → unreadable → deny" deny "wrapped command"
lc ok "GIT_DIR=/x/.git git commit -m x"; expect "GIT_DIR → unreadable → deny here" deny "wrapped command"
lc ok "git --git-dir=/x/.git --work-tree=/x commit -m x"; expect "--git-dir → unreadable → deny here" deny "wrapped command"
rm -f "$R/docs/bugs/B-7/bug-disposition.json"; mkdir -p "$R/docs/bugs/B-8"
printf -- '---\nstatus: approved\nlifecycle_record: sha256:ab\n---\n' >"$R/docs/bugs/B-8/bug-work-plan.md"
lc staged "git commit -m x";    expect "plan marker only (record gone) → still checked" deny "CLOSED_WORK_STAGED"
git -C "$R" switch -q main
lc staged "git commit -m x";    expect "protected branch wins over the boundary" deny "protected branch"
# 0.9.1: the check has its own deadline inside the hook's (Yagil: fail closed, with a way forward)
git -C "$R" switch -q work
t0=$SECONDS; PG_COMMIT_CHECK_BUDGET=2 lc slow "git commit -m x"; t1=$SECONDS
expect "check runs out of time → deny, retry once" deny "didn't finish in time" "Commit on work"
[ $((t1 - t0)) -le 4 ] && ok || bad "deadline" "hook took $((t1 - t0)) s with a 2 s budget"
sleep 1; pgrep -f "fake-slow-$$" >/dev/null && bad "deadline" "the plugin's node was left running" || ok
t0=$SECONDS; PG_COMMIT_CHECK_BUDGET=2 lc stubborn "git commit -m x"; t1=$SECONDS
expect "a check that ignores TERM → still denied" deny "didn't finish in time"
[ $((t1 - t0)) -le 6 ] && ok || bad "stubborn" "hook took $((t1 - t0)) s"
sleep 1; pgrep -f "fake-slow-$$" >/dev/null && bad "stubborn" "the process survived KILL" || ok
PG_COMMIT_CHECK_BUDGET=0 lc ok "git commit -m x"; expect "budget already spent → still asks the plugin (1 s floor)" ask "Commit on work"
t0=$SECONDS; PG_COMMIT_CHECK_BUDGET=20 lc ok "git commit -m x"; t1=$SECONDS
expect "fast answer inside the budget → ask" ask "CLOSED_WORK_UNCOMMITTED"
[ $((t1 - t0)) -le 2 ] && ok || bad "fast path" "hook waited $((t1 - t0)) s for its own watchdog"
pgrep -f "sleep 20" >/dev/null && bad "fast path" "the watchdog's sleep was left running" || ok
OUT="$(jq -cn --arg c "git commit -m x" --arg d "$R" '{session_id:"s",cwd:$d,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}' \
  | env SECONDS=500 PG_PLUGINS_FILE="$WORK/plugins.json" PG_NODE="$WORK/node" FAKE_DEV=okslow PG_COMMIT_CHECK_BUDGET=20 "$HOOK" 2>"$WORK/err")"; RC=$?; ERR="$(cat "$WORK/err")"
expect "SECONDS from the environment doesn't spend the budget (2 s answer, 20 s budget)" ask "CLOSED_WORK_UNCOMMITTED"
PG_COMMIT_CHECK_BUDGET=abc lc ok "git commit -m x"; expect "a bad budget value → default" ask "CLOSED_WORK_UNCOMMITTED"
PG_COMMIT_CHECK_BUDGET=09 lc ok "git commit -m x";  expect "a leading zero isn't octal" ask "CLOSED_WORK_UNCOMMITTED"
# no pgrep (Git Bash): the tree is found through ps -ef — a PATH with everything but pgrep / pkill
NP="$WORK/nopgrep"; mkdir -p "$NP"
for d in $(printf '%s' "$PATH" | tr ':' ' '); do
  for p in "$d"/*; do b="${p##*/}"; [ -x "$p" ] && [ ! -e "$NP/$b" ] && ln -s "$p" "$NP/$b" 2>/dev/null; done
done
rm -f "$NP/pgrep" "$NP/pkill"
env PATH="$NP" sh -c "command -v pgrep" >/dev/null && bad "no pgrep" "setup: pgrep still on PATH" || ok
t0=$SECONDS; PATH="$NP" PG_COMMIT_CHECK_BUDGET=2 lc slow "git commit -m x"; t1=$SECONDS
expect "no pgrep: still denied in time" deny "didn't finish in time"
sleep 1; pgrep -f "fake-slow-$$" >/dev/null && bad "no pgrep" "the plugin's process was left running" || ok

# --- switches / robustness -------------------------------------------------------------
fresh; mk notes.md
OUT="$(jq -cn --arg d "$R" '{cwd:$d,tool_input:{command:"git add notes.md"}}' | PG_COMMIT_GUARD=off "$HOOK")"; RC=$?; ERR=""
expect "PG_COMMIT_GUARD=off" none
OUT="$(echo 'not json git' | "$HOOK" 2>&1)"; RC=$?; ERR=""
expect "garbage payload" none
OUT="$(jq -cn --arg d "$R" '{cwd:$d,tool_input:{command:"git add notes.md"}}' | PG_ALLOWLIST=/nope "$HOOK" 2>&1)"; RC=$?; ERR=""
expect "missing allowlist fails open" none
run "git add \"unterminated";           expect "unbalanced quote add → no crash" none

# speed: the common no-git path must be instant
# --- 0.9.4: merge and release are never covered by a plugin approval --------------------------------
fresh
# variants first: wrappers, separators, case, line breaks, quotes, paths, global flags, REST / GraphQL
for c in 'gh pr merge 12 --squash' 'gh pr merge' 'gh -R o/r pr merge 12' 'gh --repo o/r pr merge 12' \
  'GH_TOKEN=x gh pr merge 12' 'env gh pr merge 12' 'command gh pr merge' '/opt/homebrew/bin/gh pr merge 12' \
  'git status && gh pr merge 12' 'git status; gh pr merge 12' 'echo y | gh pr merge 12' "bash -c 'gh pr merge 12'" \
  'eval "gh pr merge 12"' 'GH pr MERGE 12' 'gh pr \
merge 12' 'gh "pr" "merge" 12' 'gh pr merge --auto --squash' 'cd $DIR && gh pr merge 1' \
  'gh api -X PUT repos/o/r/pulls/12/merge' "gh api graphql -f query='mutation { mergePullRequest(input:{}) { clientMutationId } }'" \
  "gh api graphql -f query='mutation { enablePullRequestAutoMerge(input:{}) { clientMutationId } }'" \
  'curl -X PUT -H "Authorization: token t" https://api.github.com/repos/o/r/pulls/12/merge' \
  'curl -X POST -u u:t https://api.bitbucket.org/2.0/repositories/w/r/pullrequests/12/merge' \
  'glab mr merge 5' 'curl -X PUT https://gitlab.com/api/v4/projects/1/merge_requests/5/merge' \
  'glab api -X PUT projects/1/merge_requests/5/merge' 'curl --request POST https://api.github.com/repos/o/r/merges -d @b.json' \
  '\gh pr merge 3' 'xargs gh pr merge < ids' 'gh api -XPUT repos/o/r/pulls/1/merge' 'gh api --method=PUT repos/o/r/pulls/1/merge' \
  'gh api repos/o/r/pulls/1/merge -X PUT' 'sudo gh pr merge 1' '(gh pr merge 1)' 'x=$(gh pr merge 1)' 'if gh pr merge 1; then :; fi'; do
  runm auto "$c"; expect "merge asked: $c" ask "Merge a pull request"
done
for c in 'gh release create v1.2.0 --notes x' 'gh release upload v1 a.zip' 'gh -R o/r release delete v1' \
  'gh release edit v1 --draft=false' 'glab release create v1' 'gh api -X POST repos/o/r/releases -f tag_name=v1' \
  'gh api --method POST repos/o/r/releases --input r.json' 'gh api repos/o/r/releases -F tag_name=v1'; do
  runm auto "$c"; expect "release asked: $c" ask "Publish or change a release"
done
runm auto "gh alias set m 'pr merge'"; expect "gh alias set → asked (could hide a merge)" ask "Create a command alias"
for c in 'gh pr view 12' 'gh pr list --search merge' 'gh pr checks 12' 'gh pr view 12 --json mergeable' \
  'gh pr create --draft --base main --title x --body-file /tmp/b' 'gh pr ready 12' 'gh release list' 'gh release view v1' \
  'gh api repos/o/r/releases' 'gh api repos/o/r/pulls/12' 'git merge main' 'echo merge; grep -r release docs' \
  'gh alias list' 'git log --merges' 'grep -rn "gh pr merge" docs' 'git log | grep "gh release create"' \
  'rg "gh alias set" .' 'echo run gh pr merge later' 'gh api repos/o/r/pulls/12/merge' 'curl https://api.github.com/repos/o/r/pulls/1/merge' \
  'gh api repos/o/r/releases/latest'; do
  runm auto "$c"; expect "not a merge / release: $c" none
done
runm bypassPermissions 'gh pr merge 12'; expect "merge in bypass mode → deny (no prompt can show)" deny "no permission prompt"
runm dontAsk 'gh release create v1'; expect "release in dontAsk mode → deny" deny "dontAsk"
runm bypassPermissions 'grep -rn "gh pr merge" docs'; expect "a grep that mentions a merge isn't denied in bypass" none
mk src/c.kt; git -C "$R" add src/c.kt
runm auto 'git commit -m "docs: explain gh pr merge"'; expect "a commit message that mentions a merge → only the commit line" ask "Commit on work" "Merge a pull request"
git -C "$R" reset -q
runm default 'gh pr merge 12'; expect "merge in default mode → ask" ask "Merge a pull request"
mk src/m.kt; git -C "$R" add src/m.kt
runm auto 'git commit -m x && gh pr merge 12'; expect "commit + merge → both in one prompt" ask "Merge a pull request"
case "$OUT" in *"Commit on work"*) ok ;; *) bad "commit + merge lists the commit too" "$OUT" ;; esac
fresh; git -C "$R" switch -q main
runm auto 'git push origin main && gh pr merge 12'; expect "push to main + merge → the branch deny wins" deny "protected branch"

# --- 0.9.4: dev plugin 0.9.7's own decision prompt and its advance delivery authorisation -------------
# A stand-in dev plugin: its guard answers whatever $DEVP/answer holds (SLEEP → never answers in time).
DEVP="$WORK/devp"; mkdir -p "$DEVP/.claude-plugin" "$DEVP/hooks/lib"
printf '{"name":"ono-mobile-dev-plugin","version":"0.9.7","hooks":["./hooks/protect-secrets.json","./hooks/confirm-decision-calls.json"]}\n' >"$DEVP/.claude-plugin/plugin.json"
printf '#!/usr/bin/env bash\n' >"$DEVP/hooks/confirm-decision-calls.sh"
printf '%s\n' 'import { readFileSync } from "fs";' \
  'const a = readFileSync(new URL("../../answer", import.meta.url), "utf-8").trim();' \
  'if (a === "SLEEP") setTimeout(() => {}, 60000);' \
  'else if (a === "LATE") { setTimeout(() => {}, 60000); process.on("SIGTERM", () => { process.stdout.write(readFileSync(new URL("../../late", import.meta.url), "utf-8")); process.exit(0); }); }' \
  'else process.stdout.write(a + "\n");' >"$DEVP/hooks/lib/decision-call-guard.mjs"
printf '{"version":2,"plugins":{"ono-mobile-dev-plugin@ono-plugin-marketplace":[{"scope":"user","installPath":"%s","version":"0.9.7"}]}}' "$DEVP" >"$WORK/dev097.json"
ALLOW_DELIVERY='{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"Delivery authorised in advance for feature:login (commit): the ready decision is recorded and current."}}'
answer() { printf '%s\n' "$1" >"$DEVP/answer"; }
answer '{}'
# sysmsg NAME — no permission decision, only Guardian's one-line note
sysmsg() {
  if [ "$RC" -eq 0 ] && printf '%s' "$OUT" | jq -e '(.hookSpecificOutput == null) and (.systemMessage | test("ready decision"))' >/dev/null 2>&1; then ok
  else bad "$1" "want a systemMessage only"; fi
}
export PG_PLUGINS_FILE="$WORK/dev097.json"
ASK='{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"ONO DECISION — Approve the plan"}}'
DENY='{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"A Dev Plugin decision helper may run only as one simple command"}}'
# session-start.sh records the dev plugin each session loaded (session "s" in these payloads)
mkdir -p "$PG_LOG_DIR/.state"; printf '%s\n' "$DEVP" >"$PG_LOG_DIR/.state/dev-root-s"
answer "$ASK"
fresh
runm auto "$H/work-approval.ts\" approve docs/login/fa.md --kind feature-planning --by \"Dana dana@x\" --fingerprint sha256:ab"
expect "dev 0.9.7 hook active: a plain decision call → Guardian adds no second text" none
runm auto "$H/edit-approval.ts\" approve bug:B-1 --by d --plan-fingerprint sha256:ab"; expect "0.9.7: edit-approval → left to the dev plugin" none
runm auto "$H/qa-handoff-gate.ts\" approve bug:B-1 --by d"; expect "0.9.7: qa-handoff-gate → left to the dev plugin" none
runm bypassPermissions "$H/work-approval.ts\" approve p.md --by d --fingerprint f"; expect "0.9.7: bypass still denied by Guardian" deny "bypassPermissions"
runm someFutureMode "$H/work-approval.ts\" approve p.md --by d --fingerprint f"; expect "0.9.7: unknown mode still denied" deny
runm auto "$H/work-approval.ts\" approve a.md --by d; $H/lifecycle-lock.ts\" recover bug:B-1"; expect "0.9.7: two decisions still denied" deny "holds 2 decisions"
runm auto "S=\"/p/scripts/work-approval.ts\"; node --no-warnings \"\$S\" approve p.md --by d"; expect "0.9.7: a call Guardian can't read → still asked" ask "couldn't read this call exactly"
# 0.9.5: a decision and a merge / release / alias in one command → denied (one click would answer
# both; dev 0.9.8 asks with only the merge text, so Guardian must not stand down on it)
runm auto "$H/work-approval.ts\" approve p.md --by d --fingerprint f && gh pr merge 3"; expect "decision + merge → deny (one click, two decisions)" deny "a merge, a release or a command alias"
MERGEASK='{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"Merge a pull request — a separate decision"}}'
answer "$MERGEASK"
runm auto "$H/work-approval.ts\" approve p.md --by d --fingerprint f && gh pr merge 3"; expect "dev 0.9.8 asks only about the merge → still deny" deny "holds a dev plugin decision"
runm auto "$H/bug-transition.ts\" apply close bug:B-1 --expect t --by d; gh release create v1"; expect "decision + release → deny" deny "holds a dev plugin decision"
runm auto "$H/edit-approval.ts\" approve bug:B-1 --by d --plan-fingerprint sha256:ab
gh pr merge 3"; expect "decision + merge on the next line → deny" deny "holds a dev plugin decision"
runm auto "$H/qa-handoff-gate.ts\" approve bug:B-1 --by d && gh alias set m 'pr merge'"; expect "decision + gh alias set → deny" deny "holds a dev plugin decision"
runm auto "bash -c 'node /p/scripts/work-approval.ts approve p.md --by d && gh pr merge 3'"; expect "decision + merge inside bash -c → deny" deny "holds a dev plugin decision"
runm auto "$H/Work-Approval.ts\" approve p.md --by d --fingerprint f && gh pr merge 3"; expect "mis-spelled decision + merge → deny" deny "holds a dev plugin decision"
# the dev plugin asks about something else (0.9.8: a merge only mentioned in an argument) → one prompt
# that may never name the decision → refused; Guardian stands down only on its "ONO DECISION" ask
runm auto "$H/work-approval.ts\" approve p.md --by d --reason \"then gh pr merge 3\" --fingerprint f"; expect "dev asks only about a merge mentioned in --reason → deny" deny "about something else"
runm auto "$H/work-approval.ts\" approve p.md --by d --fingerprint f; echo \"next: gh pr merge 3\""; expect "dev asks only about a merge in an echo → deny" deny "about something else"
runm auto "$H/feature-questions.ts\" accept login --by d && gh pr merge 3"; expect "feature-questions decision + merge → deny" deny "holds a dev plugin decision"
runm auto "$H/bug-verification.ts\" record bug:B-1 --by d; gh release create v1"; expect "bug-verification record + release → deny" deny "holds a dev plugin decision"
runm auto "$H/feature-questions.ts\" accept login --by d --reason \"then gh pr merge 3\""; expect "feature-questions with a merge only in --reason, dev asks merge-only → deny" deny "about something else"
runm auto "$H/bug-verification.ts\" record bug:B-1 --by d --note \"gh release create v1\""; expect "bug-verification with a release in --note, dev asks other → deny" deny "about something else"
answer '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"Runs inline code"}}'
runm auto "$H/work-approval.ts\" approve p.md --by d --fingerprint f"; expect "dev asks with any other text → deny" deny "about something else"
answer '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"Merge (ONO DECISION — x)"}}'
runm auto "$H/work-approval.ts\" approve p.md --by d --fingerprint f"; expect "ONO DECISION not at the start of the reason → deny" deny "about something else"
answer '{}'
runm auto "$H/work-approval.ts\" approve p.md --by d --fingerprint f && gh pr view 3"; expect "decision + reading a PR → Guardian's own prompt" ask "record a plan approval"
runm auto "$H/feature-questions.ts\" accept login --by d && gh pr view 3"; expect "feature-questions + reading a PR → nothing from Guardian" none
runm auto "git log | grep \"feature-questions.ts accept\""; expect "a grep that mentions feature-questions accept → nothing" none
answer "$ASK"
runm auto "$H/work-approval.ts\" approve p.md --by d --fingerprint f"; expect "dev asks with ONO DECISION → Guardian silent" none
answer "$DENY"
runm auto "$H/work-approval.ts\" approve p.md --by d --fingerprint f"; expect "0.9.7: the dev guard denies → Guardian silent (its deny wins)" none
# review 2026-12-21: a spelling the dev guard misses (case-insensitive disk) must still get a prompt
answer '{}'
runm auto "$H/Work-Approval.ts\" approve p.md --by d --fingerprint f"; expect "dev guard says nothing (Work-Approval.ts) → Guardian asks" ask "record a plan approval"
answer 'garbage'
runm auto "$H/work-approval.ts\" approve p.md --by d --fingerprint f"; expect "dev guard gives no JSON → Guardian asks" ask "record a plan approval"
answer "$ASK"
rm -f "$PG_LOG_DIR/.state/dev-root-s"
runm auto "$H/work-approval.ts\" approve p.md --by d --fingerprint f"; expect "no session record (session started before) → Guardian asks" ask "record a plan approval"
printf '/old/dev/0.9.6\n' >"$PG_LOG_DIR/.state/dev-root-s"
runm auto "$H/work-approval.ts\" approve p.md --by d --fingerprint f"; expect "session loaded an older dev plugin (update not reloaded) → Guardian asks" ask "record a plan approval"
printf '%s\n' "$DEVP" >"$PG_LOG_DIR/.state/dev-root-s"
printf '{"enabledPlugins":{"ono-mobile-dev-plugin@ono-plugin-marketplace":false}}' >"$WORK/claude/settings.json"
runm auto "$H/work-approval.ts\" approve p.md --by d --fingerprint f"; expect "dev plugin turned off → Guardian asks itself" ask "record a plan approval"
rm -f "$WORK/claude/settings.json"
mv "$DEVP/hooks/confirm-decision-calls.sh" "$DEVP/hooks/x"
runm auto "$H/work-approval.ts\" approve p.md --by d --fingerprint f"; expect "no confirm-decision-calls hook (0.9.6) → Guardian asks itself" ask "record a plan approval"
mv "$DEVP/hooks/x" "$DEVP/hooks/confirm-decision-calls.sh"
cp "$DEVP/.claude-plugin/plugin.json" "$WORK/pj"
printf '{"name":"ono-mobile-dev-plugin","version":"0.9.7","hooks":["./hooks/protect-secrets.json"]}\n' >"$DEVP/.claude-plugin/plugin.json"
runm auto "$H/work-approval.ts\" approve p.md --by d --fingerprint f"; expect "hook not registered in plugin.json → Guardian asks itself" ask "record a plan approval"
cp "$WORK/pj" "$DEVP/.claude-plugin/plugin.json"

# delivery: Guardian's commit / push prompt is dropped only on the plugin guard's own "Delivery authorised"
fresh; mk src/a.kt; git -C "$R" add src/a.kt
answer "$ALLOW_DELIVERY"
runm auto 'git commit -m "feat(login): sign in"'; sysmsg "authorised delivery commit → no second prompt, one note"
runm auto 'git push -u origin work'; sysmsg "authorised delivery push → no second prompt"
git -C "$R" config remote.origin.push refs/heads/work:refs/heads/main
runm auto 'git push -u origin work'; expect "push refspec maps work → main: the branch deny wins" deny "push to main"
git -C "$R" config remote.origin.push refs/heads/work:refs/heads/elsewhere
runm auto 'git push -u origin work'; expect "any configured push refspec → never skipped, asked" ask "Push work"
git -C "$R" config --unset remote.origin.push
runm default 'git commit -m "feat(login): sign in"'; sysmsg "authorised delivery in default mode too"
answer '{}'
runm auto 'git commit -m "feat(login): sign in"'; expect "no ready decision (guard says nothing) → asked as before" ask "Commit on work"
answer '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"Ono Dev Plugin routine helper (x y): never a human decision."}}'
runm auto 'git commit -m x'; expect "guard allows, but not as a delivery → asked" ask "Commit on work"
answer 'not json at all'
runm auto 'git commit -m x'; expect "guard gives garbage → asked" ask "Commit on work"
answer "$ALLOW_DELIVERY"
runm auto 'git commit -m x && gh pr merge 1'; expect "delivery + merge → asked" ask "Merge a pull request"
mk docs/notes.md; git -C "$R" add docs/notes.md
runm auto 'git commit -m x'; expect "delivery with a stray document staged → still left out (deny)" deny "Left out of the commit"
git -C "$R" rm -q --cached docs/notes.md
runm auto 'PG_INCLUDE_FILES=1 git add docs/notes.md'; expect "delivery doesn't cover files the employee must name → asked" ask "Add non-code files"
runm auto 'bash -c "git commit -m x"'; expect "delivery doesn't cover a wrapped commit → asked" ask "inside a command Guardian can't fully read"
mk .env "K=1"; git -C "$R" add -f .env
runm auto 'git commit -m x'; expect "delivery never lets a secret in" deny "must never be committed"
git -C "$R" rm -q --cached .env; rm -f "$R/.env"
git -C "$R" switch -q main
runm auto 'git commit -m x'; expect "delivery on main → protected-branch deny wins" deny "protected branch"
runm auto 'git push origin main'; expect "delivery push to main → deny" deny "protected branch"
git -C "$R" switch -q work
printf '{"enabledPlugins":{"ono-mobile-dev-plugin@ono-plugin-marketplace":false}}' >"$WORK/claude/settings.json"
runm auto 'git commit -m x'; expect "dev plugin turned off → its guard isn't asked, commit asked" ask "Commit on work"
rm -f "$WORK/claude/settings.json"
answer SLEEP
t=$(date +%s); PG_DELIVERY_BUDGET=3 runm auto 'git commit -m x'; expect "guard too slow → asked (never an unasked commit)" ask "Commit on work"
el=$(( $(date +%s) - t )); [ "$el" -ge 3 ] && [ "$el" -le 9 ] && ok || bad "slow guard is asked, then cut off at the budget" "took ${el}s"
# a guard that only answers once it is being stopped: its late "allowed" never counts
printf '%s\n' "$ALLOW_DELIVERY" >"$DEVP/late"; answer LATE
PG_DELIVERY_BUDGET=3 runm auto 'git commit -m x'; expect "late 'Delivery authorised' (after the deadline) → asked" ask "Commit on work"
answer '{}'
export PG_PLUGINS_FILE="$WORK/no-plugins.json"

start=$(date +%s)
i=0; while [ $i -lt 20 ]; do run "npm test"; i=$((i + 1)); done
[ $(( $(date +%s) - start )) -le 2 ] && ok || bad "speed" "20 non-git runs took >2s"

echo
echo "pre-tool-use.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
