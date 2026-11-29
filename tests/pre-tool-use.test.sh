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
start=$(date +%s)
i=0; while [ $i -lt 20 ]; do run "npm test"; i=$((i + 1)); done
[ $(( $(date +%s) - start )) -le 2 ] && ok || bad "speed" "20 non-git runs took >2s"

echo
echo "pre-tool-use.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
