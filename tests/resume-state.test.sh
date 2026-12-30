#!/usr/bin/env bash
# Tests for scripts/resume-state.sh — fixtures in the exact formats the Ono plugins write
# (docs/resume-state.md).
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
RS="$HERE/../scripts/resume-state.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/pg-resume.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
# the installed dev plugin's version picks the next steps (0.8.0+: feature review record, /pre-pr)
printf '{"plugins":{"ono-mobile-dev-plugin@ono-plugin-marketplace":[{"installPath":"/x","version":"0.8.0"}]}}' >"$WORK/dev08.json"
printf '{"plugins":{"ono-mobile-dev-plugin@ono-plugin-marketplace":[{"installPath":"/x","version":"0.7.7"}]}}' >"$WORK/dev07.json"
# 0.9.6: approvals through the plugin's prompt; 0.9.7: one planning approval, verification runs itself
printf '{"plugins":{"ono-mobile-dev-plugin@ono-plugin-marketplace":[{"installPath":"/x","version":"0.9.6"}]}}' >"$WORK/dev096.json"
printf '{"plugins":{"ono-mobile-dev-plugin@ono-plugin-marketplace":[{"installPath":"/x","version":"0.9.7"}]}}' >"$WORK/dev097.json"
printf '{"plugins":{"ono-mobile-dev-plugin@ono-plugin-marketplace":[{"installPath":"/x","version":"0.10.0"}]}}' >"$WORK/dev010.json"
# 0.9.10: Execution Blocks, each verified once (/verify-block)
printf '{"plugins":{"ono-mobile-dev-plugin@ono-plugin-marketplace":[{"installPath":"/x","version":"0.9.10"}]}}' >"$WORK/dev0910.json"
printf '{"plugins":{"ono-mobile-dev-plugin@ono-plugin-marketplace":[{"installPath":"/x","version":"0.9.9"}]}}' >"$WORK/dev099.json"
export PG_PLUGINS_FILE="$WORK/dev08.json"
PASS=0 FAIL=0
ok() { PASS=$((PASS + 1)); }
bad() { FAIL=$((FAIL + 1)); echo "FAIL $1"; [ -n "${2:-}" ] && printf '     got: %s\n' "$2"; }
# expect <name> <dir> <substring>  — output contains it
expect() { local o; o="$("$RS" "$2" 2>&1)"; case "$o" in *"$3"*) ok ;; *) bad "$1" "$o" ;; esac; }
# expect_none <name> <dir> [substring] — no output (or not containing substring)
expect_none() {
  local o; o="$("$RS" "$2" 2>&1)"
  if [ -n "${3:-}" ]; then case "$o" in *"$3"*) bad "$1" "$o" ;; *) ok ;; esac
  else [ -z "$o" ] && ok || bad "$1" "$o"; fi
}
# w <path> <<EOF … EOF. PG_TEST_CRLF=1 writes CRLF, as a Windows checkout with
# core.autocrlf=true has every document — the whole suite runs again that way below.
if [ -n "${PG_TEST_CRLF:-}" ]; then w() { mkdir -p "$(dirname "$1")" && sed 's/$/\r/' >"$1"; }
else w() { mkdir -p "$(dirname "$1")" && cat >"$1"; }; fi
repo() { mkdir -p "$1" && git -C "$1" init -q; }

# ---------- dev features ----------
fa() { # fa <repo> <feature> <status>
  w "$1/docs/$2-feature-analysis.md" <<EOF
# Feature Analysis

\`\`\`yaml
doc_schema_version: 3
feature: $2
dd_link:
surface: app
repo_knowledge_status: complete
status: $3 # proposed | approved
\`\`\`

## Summary
EOF
}
dd() {
  w "$1/docs/$2-DD.md" <<EOF
# DD

\`\`\`yaml
doc_schema_version: 2
feature: $2
feature_analysis_link: docs/$2-feature-analysis.md
detail_level: standard
status: $3
\`\`\`
EOF
}
dp() {
  w "$1/docs/$2-dev-plan.md" <<EOF
# Dev Plan
<!--
## not a heading — inside a comment
-->

\`\`\`yaml
doc_schema_version: 1
feature: $2
dd_link: docs/$2-DD.md
status: $3
\`\`\`
EOF
}
tb() { # tb <repo> <feature> <status> [qa_handoff_link] [more body]
  w "$1/docs/$2-task-breakdown.md" <<EOF
# Task Breakdown

\`\`\`yaml
doc_schema_version: 1
feature: $2
feature_analysis_link: docs/$2-feature-analysis.md
dd_link: docs/$2-DD.md
dev_plan_link: docs/$2-dev-plan.md
qa_handoff_link: ${4:-}
status: $3
\`\`\`

## Tasks

| id | description | platform | files touched | depends-on | size | acceptance criteria |
|----|-------------|----------|---------------|------------|------|---------------------|
| T1 | one | rn | a.ts | — | S | x |
| T2 | two | rn | b.ts | T1 | M | y |
| T3 | three | rn | c.ts | T2 | S | z |
${5:-}
EOF
}
state() { # state <repo> <feature> <T1-state> <T2-state> <T3-state>
  w "$1/docs/tasks/$2-task-state.json" <<EOF
{
  "taskStateSchemaVersion": 1,
  "feature": "$2",
  "tasks": {
    "T1": {
      "attempt": 1,
      "validation": [
        {
          "state": "ignored-nested"
        }
      ],
      "state": "$3"
    },
    "T2": {
      "state": "$4"
    },
    "T3": {
      "provenance": "plugin-verified",
      "state": "$5"
    }
  },
  "notTasks": {
    "T2": {
      "state": "complete"
    }
  }
}
EOF
}

R="$WORK/dev"; repo "$R"
expect_none "no docs → silent" "$R"
fa "$R" login proposed
expect "FA proposed → approval" "$R" "feature login · feature analysis waiting for approval · next: your step — approve the analysis (status: approved), then /dev-design-start login"
PG_PLUGINS_FILE="$WORK/dev096.json" expect "0.9.6: FA proposed → the plugin's prompt, never a status edit" "$R" "feature analysis waiting for approval · next: /dev-design-start login — it asks for your approval of the analysis first, in a Claude Code prompt (never edit status by hand)"
PG_PLUGINS_FILE="$WORK/dev097.json" expect "0.9.7: FA draft → the design comes next, approved once later" "$R" "analysis written, no design doc yet · next: /dev-design-start login — planning is approved once, after the breakdown"
PG_PLUGINS_FILE="$WORK/dev010.json" expect "0.10.0 counts as newer than 0.9.7" "$R" "analysis written, no design doc yet"
PG_PLUGINS_FILE="$WORK/dev097.json" expect_none "0.9.7: no 'status: approved' advice" "$R" "status: approved"
fa "$R" login approved
expect "FA approved → /dev-design-start" "$R" "analysis approved, no design doc yet · next: /dev-design-start login"
dd "$R" login draft
expect "DD draft → approval" "$R" "design doc waiting for approval · next: your step — approve the DD"
PG_PLUGINS_FILE="$WORK/dev096.json" expect "0.9.6: DD draft → the plugin's prompt" "$R" "design doc waiting for approval · next: /dev-feature-start login — it asks for your approval of the design first"
PG_PLUGINS_FILE="$WORK/dev097.json" expect "0.9.7: DD draft → breakdown next" "$R" "design written, no task breakdown yet · next: /dev-feature-start login — planning is approved once, after the breakdown"
dd "$R" login approved
expect "DD approved → /dev-feature-start" "$R" "design approved, no task breakdown yet · next: /dev-feature-start login"
dp "$R" login draft; tb "$R" login approved
expect "DP draft → plan approval" "$R" "dev plan + task breakdown waiting for approval"
dp "$R" login approved; tb "$R" login draft
expect "TB draft → plan approval" "$R" "dev plan + task breakdown waiting for approval"
PG_PLUGINS_FILE="$WORK/dev096.json" expect "0.9.6: TB draft → the plugin's prompt" "$R" "dev plan + task breakdown waiting for approval · next: /dev-feature-start login — it asks for your approval in a Claude Code prompt (never edit status by hand)"
PG_PLUGINS_FILE="$WORK/dev097.json" expect "0.9.7: TB draft → one planning approval" "$R" "planning written, waiting for your approval · next: /dev-feature-start login — it shows the plan and asks for your one planning approval in a Claude Code prompt"
tb "$R" login approved
expect "TB approved, no state → T1" "$R" "implementing (0/3 tasks complete) · next: /implement-task login T1"
state "$R" login complete in-progress ""
expect "partial state → first non-complete" "$R" "implementing (1/3 tasks complete) · next: /implement-task login T2"
state "$R" login complete complete failed
expect "failed task → re-run it" "$R" "implementing (2/3 tasks complete) · next: /implement-task login T3"
state "$R" login complete complete complete
expect "all complete, no review record → /review-code --feature" "$R" "all 3 tasks complete, not reviewed yet · next: /review-code --feature login"
PG_PLUGINS_FILE="$WORK/dev07.json" expect "all complete, dev plugin 0.7.7 → review + QA notes" "$R" "all 3 tasks complete, not handed to QA yet · next: /review-code (if not done yet), then /create-dev-qa-notes login"
w "$R/docs/reviews/login/review.md" <<'EOF'
# Internal review — login
EOF
expect "reviewed → /pre-pr, then QA notes" "$R" "reviewed, not handed to QA yet · next: /pre-pr feature:login (skips itself if already done), then /create-dev-qa-notes login"
rm -rf "$R/docs/reviews"
# 0.9.10 Execution Blocks (docs/planning-doc-contract.md § Execution Blocks, templates/task-breakdown-template.md):
# block rows are never tasks; a block whose tasks are all complete is verified (/verify-block) before anything else
BLK='
<!--
Execution Blocks (0.9.10, optional)
## Execution Blocks
| block | tasks | rationale | verification scenario | risk |
| B9 | T3 | in a comment | not read | normal |
-->

## Execution Blocks

| block | tasks | rationale | verification scenario | risk |
|---|---|---|---|---|
| B1 | `T1`–`T2` | one flow | log in end to end | normal |
| B2 | T3 | alone | the badge shows | trivial |'
tb "$R" login approved "" "$BLK"
PG_PLUGINS_FILE="$WORK/dev0910.json" expect "0.9.10: all complete, block B1 not verified → /verify-block" "$R" "block B1 implemented, not verified yet (3/3 tasks complete) · next: /verify-block feature:login/B1"
PG_PLUGINS_FILE="$WORK/dev099.json" expect "0.9.9: block rows are not tasks (3 tasks, not 5)" "$R" "all 3 tasks complete, not reviewed yet · next: /review-code --feature login"
PG_PLUGINS_FILE="$WORK/dev099.json" expect_none "0.9.9: no /verify-block (the command doesn't exist there)" "$R" "verify-block"
state "$R" login complete complete in-progress
PG_PLUGINS_FILE="$WORK/dev0910.json" expect "0.9.10: B1 implemented, T3 still open → the block's verification first" "$R" "block B1 implemented, not verified yet (2/3 tasks complete) · next: /verify-block feature:login/B1"
vb() { # vb <block> <status> — the frontmatter block-verification.ts render() writes
  w "$R/docs/reviews/login/verification-$1.md" <<EOF
---
verification_schema: 1
work_type: feature-block
feature: login
block: $1
risk: normal
status: $2
generated_by: bug-verification
---

# Execution Block $1 Verification, login
status: passed
EOF
}
vb B1 incomplete
PG_PLUGINS_FILE="$WORK/dev0910.json" expect "0.9.10: B1 checklist generated, not walked → still the block's verification" "$R" "block B1 verification started, not finished (2/3 tasks complete) · next: /verify-block feature:login/B1"
vb B1 failed
PG_PLUGINS_FILE="$WORK/dev0910.json" expect "0.9.10: B1 verification failed → /verify-block shows what to fix" "$R" "block B1 verification failed"
w "$R/docs/reviews/login/verification-B1.md" <<'EOF'
# no frontmatter
status: passed
EOF
PG_PLUGINS_FILE="$WORK/dev0910.json" expect "0.9.10: status outside the frontmatter doesn't count" "$R" "next: /verify-block feature:login/B1"
vb B1 passed
PG_PLUGINS_FILE="$WORK/dev0910.json" expect "0.9.10: B1 verified → the next block (T3 is in B2)" "$R" "implementing (2/3 tasks complete) · next: /implement-task login B2"
PG_PLUGINS_FILE="$WORK/dev0910.json" expect_none "0.9.10: a block in a comment is not read" "$R" "B9"
state "$R" login complete complete complete
PG_PLUGINS_FILE="$WORK/dev0910.json" expect "0.9.10: B2 next once its task is complete" "$R" "block B2 implemented, not verified yet (3/3 tasks complete) · next: /verify-block feature:login/B2"
vb B2 passed
PG_PLUGINS_FILE="$WORK/dev0910.json" expect "0.9.10: every block verified → review" "$R" "all 3 tasks complete, not reviewed yet · next: /review-code --feature login"
state "$R" login complete "" ""
PG_PLUGINS_FILE="$WORK/dev0910.json" expect "0.9.10: a block partly done → the rest of the block in one run" "$R" "implementing (1/3 tasks complete) · next: /implement-task login B1"
PG_PLUGINS_FILE="$WORK/dev099.json" expect "0.9.9: no block runs → the task" "$R" "implementing (1/3 tasks complete) · next: /implement-task login T2"
tb "$R" login approved "" '
## Execution Blocks

| block | tasks | rationale | verification scenario | risk |
|---|---|---|---|---|
| B1 | T1 - T3 | all | end to end | normal |'
rm -rf "$R/docs/reviews"; state "$R" login complete complete complete
PG_PLUGINS_FILE="$WORK/dev0910.json" expect "0.9.10: a range written with spaces (T1 - T3)" "$R" "block B1 implemented, not verified yet (3/3 tasks complete)"
state "$R" login complete "" complete
PG_PLUGINS_FILE="$WORK/dev0910.json" expect "0.9.10: T1 - T3 includes T2 (still open → not implemented)" "$R" "implementing (2/3 tasks complete) · next: /implement-task login B1"
state "$R" login complete complete complete
PG_PLUGINS_FILE="$WORK/dev010.json" expect "0.10.0 counts as newer than 0.9.10" "$R" "next: /verify-block feature:login/B1"
for h in '## Execution Blocks ##' '##  Execution Blocks' "$(printf '##\tExecution Blocks')"; do
  tb "$R" login approved "" "
$h

| block | tasks | rationale | verification scenario | risk |
|---|---|---|---|---|
| B1 | T1–T3 | all | end to end | normal |"
  PG_PLUGINS_FILE="$WORK/dev0910.json" expect "0.9.10: heading spelled \"$h\" (planHeadings accepts it)" "$R" "block B1 implemented, not verified yet (3/3 tasks complete)"
done
w "$R/docs/login-task-breakdown.md" <<'EOF'
# Task Breakdown

```yaml
doc_schema_version: 1
feature: login
feature_analysis_link: docs/login-feature-analysis.md
dd_link: docs/login-DD.md
dev_plan_link: docs/login-dev-plan.md
qa_handoff_link:
status: approved
```

<!-- an example, commented out:
## Execution Blocks
| block | tasks | rationale | verification scenario | risk |
-->

## Tasks

| id | description | platform | files touched | depends-on | size | acceptance criteria |
|----|-------------|----------|---------------|------------|------|---------------------|
| T1 | one | rn | a.ts | — | S | x |
| T2 | two | rn | b.ts | T1 | M | y |
| T3 | three | rn | c.ts | T2 | S | z |

## Execution Blocks

| block | tasks | rationale | verification scenario | risk |
|---|---|---|---|---|
| B1 | T1 | one | x | normal | <!-- old:
| B2 | T2 | two | y | normal |
-->
EOF
PG_PLUGINS_FILE="$WORK/dev0910.json" expect "0.9.10: a commented-out section above the tasks hides no task" "$R" "block B1 implemented, not verified yet (3/3 tasks complete)"
w "$R/docs/reviews/login/verification-B1.md" <<'EOF'
---
feature: login
block: B1
---

status: passed
EOF
PG_PLUGINS_FILE="$WORK/dev0910.json" expect "0.9.10: status: passed below the frontmatter doesn't count" "$R" "next: /verify-block feature:login/B1"
awk '{ print } /^## Tasks/ { print ""; print "<!-- moved below:"; print "## Execution Blocks"; print "-->" }' "$R/docs/login-task-breakdown.md" >"$WORK/tb.tmp" && mv "$WORK/tb.tmp" "$R/docs/login-task-breakdown.md"
PG_PLUGINS_FILE="$WORK/dev0910.json" expect "0.9.10: a commented heading just above the task table hides no task" "$R" "(3/3 tasks complete)"
vb B1 passed
PG_PLUGINS_FILE="$WORK/dev0910.json" expect "0.9.10: a block row inside a comment opened mid-row is not read" "$R" "all 3 tasks complete, not reviewed yet"
tb "$R" login approved; rm -rf "$R/docs/reviews"
w "$R/docs/qa/login-qa-handoff.md" <<'EOF'
---
feature: login
generated_by: create-dev-qa-notes
status: draft
---
EOF
expect "handoff draft → sign-off" "$R" "QA notes drafted, waiting for your sign-off · next: your step — check the notes, set status: ready-for-qa"
PG_PLUGINS_FILE="$WORK/dev097.json" expect "0.9.7: handoff draft → the ready decision prompt" "$R" "QA notes drafted, waiting for your sign-off · next: /create-dev-qa-notes login — it asks for your ready decision in a Claude Code prompt"
sed -i.bak 's/^status: draft/status: ready-for-qa/' "$R/docs/qa/login-qa-handoff.md"
expect_none "handoff ready-for-qa → done, silent" "$R"
# Versioned copy: the shorter (current) path wins.
R2="$WORK/dev2"; repo "$R2"; fa "$R2" pay approved
w "$R2/docs/old/pay-feature-analysis-v1-archived.md" <<'EOF'
```yaml
feature: pay
dd_link:
surface: app
status: proposed
```
EOF
expect "shortest path wins over -v1 copy" "$R2" "feature pay · analysis approved"
# Docs in bugs/ and tasks/ are not planning docs; unrelated frontmatter is ignored.
w "$R2/docs/notes.md" <<'EOF'
---
title: hello
status: draft
---
EOF
expect_none "frontmatter without a planning key → ignored" "$R2" "notes.md"
w "$R2/docs/guide-feature-analysis.md" <<'EOF'
# Guide

## Example

```yaml
feature: example
dd_link:
surface: app
status: proposed
```
EOF
expect_none "yaml fence after a ## heading is not frontmatter" "$R2" "feature example"

# ---------- inspector in a nested project folder (yestvos/YesTVOS/) ----------
N="$WORK/nested"; repo "$N"
mkdir -p "$N/App/.ono"; echo '{}' >"$N/App/.ono/state.json"; printf '# AUDIT.md\n' >"$N/App/AUDIT.md"
expect "nested inspection found from the project folder" "$N/App" "project analysis done, project docs not finished"

# ---------- dev bugs ----------
B="$WORK/bugs"; repo "$B"
mkdir -p "$B/docs/bugs/BUG-7"
expect "bug dir, no plan → /analyze-bug" "$B" "bug BUG-7 · analysis started, no work plan yet · next: /analyze-bug BUG-7"
plan() { # plan <status> <fix_cycle> <approved_cycle>
  w "$B/docs/bugs/BUG-7/bug-work-plan.md" <<EOF
# Bug Work Plan

\`\`\`yaml
work_type: bug
bug_key: BUG-7
status: $1
fix_cycle: $2
approved_cycle: $3
\`\`\`

## Tasks

| id | description |
|----|-------------|
| T1 | first fix |
| T2 | second fix |

## Fix Cycles

### Cycle 2

| id | description |
|----|-------------|
| C2-T1 | reopen fix |
EOF
}
w "$B/docs/bugs/BUG-7/bug-work-plan.md" <<EOF
# Bug Work Plan

\`\`\`yaml
work_type: bug
bug_key: BUG-7
status: draft
fix_cycle: 1
approved_cycle: null
platform: ios
device_type: tv
\`\`\`

## Tasks

| id | description |
|----|-------------|
EOF
expect "0.7.4 scaffold, no tasks yet → analysis in progress, routing kept" "$B" "bug BUG-7 · analysis in progress, platform ios / tv already confirmed · next: /analyze-bug BUG-7 — it continues the analysis, no new detection"
plan draft 1 null
expect "plan draft → approval via /analyze-bug" "$B" "work plan (cycle 1) waiting for approval · next: /analyze-bug BUG-7"
plan approved 2 1
expect "approved_cycle ≠ fix_cycle → approval" "$B" "work plan (cycle 2) waiting for approval"
# 0.9.9: the ticket states no expected result (bug-report.json evidence, as bug-evidence.ts writes it)
plan draft 1 null
w "$B/docs/bugs/BUG-7/bug-report.json" <<'EOF'
{
  "schema": 1,
  "bug_key": "BUG-7",
  "evidence": {
    "title": "Badge count wrong",
    "expected": "",
    "expected_basis": "unknown",
    "actual": "shows 0"
  }
}
EOF
expect "0.9.9 expected unknown, not sent → QA must state it" "$B" "bug BUG-7 · expected behaviour unknown — QA / the owner must state it before the plan can be approved · next: /analyze-bug BUG-7 — it drafts the note back to QA (sent with your click, or given to you to pass on)"
w "$B/docs/bugs/BUG-7/clarification.json" <<'EOF'
{
  "schema": 1,
  "bug_key": "BUG-7",
  "operations": [
    { "op": "comment", "tool": "addOrEditJiraIssueComment", "target": "BUG-7", "payload_sha256": "sha256:ab", "result": "10001" }
  ]
}
EOF
expect "0.9.9 expected unknown, note sent → waiting for QA's answer" "$B" "bug BUG-7 · expected behaviour unknown — sent back to QA / the owner, waiting for their answer · next: /analyze-bug BUG-7 once they answer"
sed 's/"unknown"/"ambiguous"/' "$B/docs/bugs/BUG-7/bug-report.json" >"$WORK/br" && mv "$WORK/br" "$B/docs/bugs/BUG-7/bug-report.json"
expect "0.9.9 expected ambiguous → waiting too" "$B" "waiting for their answer"
sed 's/"ambiguous"/"clarified"/' "$B/docs/bugs/BUG-7/bug-report.json" >"$WORK/br" && mv "$WORK/br" "$B/docs/bugs/BUG-7/bug-report.json"
expect "0.9.9 answered (clarified) → back to the approval" "$B" "work plan (cycle 1) waiting for approval · next: /analyze-bug BUG-7"
sed 's/"clarified"/"unknown"/' "$B/docs/bugs/BUG-7/bug-report.json" >"$WORK/br" && mv "$WORK/br" "$B/docs/bugs/BUG-7/bug-report.json"
plan approved 1 1
expect_none "0.9.9 plan already approved → no clarification line" "$B" "expected behaviour unknown"
rm -f "$B/docs/bugs/BUG-7/bug-report.json" "$B/docs/bugs/BUG-7/clarification.json"
plan approved 1 1
expect "approved, no state → T1" "$B" "fixing, cycle 1 (0/2 tasks complete) · next: /implement-task bug:BUG-7 T1"
w "$B/docs/tasks/bugs/BUG-7.task-state.json" <<'EOF'
{
  "feature": "bug:BUG-7",
  "tasks": {
    "T1": {
      "state": "complete"
    },
    "T2": {
      "state": "complete"
    }
  }
}
EOF
expect "all done → verify (human)" "$B" "fix done (cycle 1), not verified yet · next: your step — /verify-fix-cycle bug:BUG-7"
PG_PLUGINS_FILE="$WORK/dev096.json" expect "0.9.6: verification is still the human's" "$B" "next: your step — /verify-fix-cycle bug:BUG-7"
PG_PLUGINS_FILE="$WORK/dev097.json" expect "0.9.7: verification runs itself" "$B" "fix done (cycle 1), not verified yet · next: /verify-fix-cycle bug:BUG-7 — it runs the checks itself and asks you only for a manual step"
w "$B/docs/bugs/BUG-7/verification-c1.md" <<'EOF'
---
status: failed
---
EOF
expect "verification failed → verify again" "$B" "/verify-fix-cycle bug:BUG-7"
sed -i.bak 's/failed/passed/' "$B/docs/bugs/BUG-7/verification-c1.md"
expect "verified → /review-code --bug" "$B" "fix verified (cycle 1), not reviewed yet · next: /review-code --bug BUG-7"
w "$B/docs/bugs/BUG-7/review-c1.md" <<'EOF'
---
review_schema: 1
---
EOF
expect "reviewed → /pre-pr, then /create-dev-qa-notes" "$B" "fix reviewed (cycle 1), not handed to QA · next: /pre-pr bug:BUG-7 (skips itself if already done), then /create-dev-qa-notes bug:BUG-7"
PG_PLUGINS_FILE="$WORK/dev07.json" expect "reviewed, dev plugin 0.7.7 → /create-dev-qa-notes" "$B" "fix reviewed (cycle 1), not handed to QA · next: /create-dev-qa-notes bug:BUG-7"
w "$B/docs/qa/bug-BUG-7-qa-handoff.md" <<'EOF'
---
work_type: bug
bug_key: BUG-7
fix_cycle: 1
status: draft
---
EOF
expect "handoff draft → sign-off" "$B" "QA notes drafted (cycle 1), waiting for sign-off"
sed -i.bak 's/status: draft/status: ready-for-qa/' "$B/docs/qa/bug-BUG-7-qa-handoff.md"
expect_none "handed to QA → silent" "$B"
plan approved 2 2
expect "cycle 2 tasks come from ### Cycle 2" "$B" "fixing, cycle 2 (0/1 tasks complete) · next: /implement-task bug:BUG-7 C2-T1"
printf '{\n  "tasks": {\n    "C2-T1": {\n      "state": "complete"\n    }\n  }\n}\n' >"$B/docs/tasks/bugs/BUG-7.task-state.json"
printf -- '---\nstatus: passed\n---\n' >"$B/docs/bugs/BUG-7/verification-c2.md"
printf -- '---\nreview_schema: 1\n---\n' >"$B/docs/bugs/BUG-7/review-c2.md"
expect "cycle-1 handoff does not cover cycle 2" "$B" "fix reviewed (cycle 2), not handed to QA · next: /pre-pr bug:BUG-7 (skips itself if already done), then /create-dev-qa-notes bug:BUG-7"

# ---------- dev bugs: 0.9.5 lifecycle record (bug-disposition.json, as bug-transition.ts writes it) ----------
L="$WORK/lifecycle"; repo "$L"; mkdir -p "$L/docs/bugs/B-1" "$L/docs/bugs/B-2"
for k in B-1 B-2; do
  printf -- '---\nwork_type: bug\nbug_key: %s\nstatus: approved\nfix_cycle: 1\napproved_cycle: 1\nlifecycle_record: sha256:aa\n---\n\n## Tasks\n\n| id | d |\n|----|---|\n| T1 | fix |\n' "$k" >"$L/docs/bugs/$k/bug-work-plan.md"
done
event() { # event <seq> <type> [kind] → one event, pretty-printed like the plugin (nested "type" keys deeper)
  printf '    {\n      "seq": %s,\n      "type": "%s",\n      "prev": null,\n      "state": {\n        "fix_cycle": 1,\n        "claims": {\n          "type": "files",\n          "files": []\n        }\n      },\n      "params": {\n        "kind": "%s"\n      },\n      "token": "t",\n      "by": "dana",\n      "reason": "r",\n      "fp": "sha256:x"\n    }' "$1" "$2" "${3:-}"
}
record() { # record <bug> <event…> — events already rendered
  local k="$1"; shift
  { printf '{\n  "schema": 1,\n  "bug_key": "%s",\n  "events": [\n' "$k"; local first=1
    for e in "$@"; do [ -n "$first" ] || printf ',\n'; first=; printf '%s' "$e"; done
    printf '\n  ]\n}\n'; } >"$L/docs/bugs/$k/bug-disposition.json"
}
printf -- '---\nwork_type: bug\nbug_key: B-2\nstatus: approved\nfix_cycle: 1\napproved_cycle: 1\n---\n\n## Tasks\n\n| id | d |\n|----|---|\n| T1 | fix |\n' >"$L/docs/bugs/B-2/bug-work-plan.md"
record B-1 "$(event 1 closed cancelled)"
o="$("$RS" "$L")"
case "$o" in *"bug B-1"*) bad "closed (cancelled) bug is never offered" "$o" ;; *) ok ;; esac
case "$o" in *"bug B-2 · fixing, cycle 1"*) ok ;; *) bad "an active bug next to a closed one is still listed" "$o" ;; esac
record B-1 "$(event 1 closed superseded)"
o="$("$RS" "$L")"; case "$o" in *"bug B-1"*) bad "superseded bug is never offered" "$o" ;; *) ok ;; esac
record B-1 "$(event 1 closed abandoned)" "$(event 2 transferred)"
o="$("$RS" "$L")"; case "$o" in *"bug B-1"*) bad "closed, then transferred → still closed" "$o" ;; *) ok ;; esac
record B-1 "$(event 1 closed cancelled)" "$(event 2 reactivated)"
expect "reactivated → listed again" "$L" "bug B-1 · fixing, cycle 1 (0/1 tasks complete) · next: /implement-task bug:B-1 T1"
record B-1 "$(event 1 history-unverified)"
expect "active with history events → listed" "$L" "bug B-1 · fixing, cycle 1"
printf '{"schema": 1, "events": []}\n' >"$L/docs/bugs/B-1/bug-disposition.json"
expect "record without events → stop, unreadable" "$L" "bug B-1 · stopped — its lifecycle record can't be read · next: /analyze-bug B-1"
printf 'not json\n' >"$L/docs/bugs/B-1/bug-disposition.json"
expect "garbage record → unreadable" "$L" "lifecycle record can't be read"
record B-1 "$(event 1 closed cancelled)"; sed -i.bak 's/$/\r/' "$L/docs/bugs/B-1/bug-disposition.json"
o="$("$RS" "$L")"; case "$o" in *"bug B-1"*) bad "CRLF record still read as closed" "$o" ;; *) ok ;; esac
rm -f "$L/docs/bugs/B-1/bug-disposition.json"*
expect "marker, record gone → stop, restore from git" "$L" "bug B-1 · stopped — its lifecycle record (bug-disposition.json) is gone · next: your step — restore it from git"
sed -i.bak '/^lifecycle_record:/d' "$L/docs/bugs/B-1/bug-work-plan.md"
record B-1 "$(event 1 closed cancelled)"; git -C "$L" add -A; git -C "$L" -c user.name=t -c user.email=t@t commit -qm r
rm -f "$L/docs/bugs/B-1/bug-disposition.json"
expect "no marker, but the record is in HEAD → missing" "$L" "lifecycle record (bug-disposition.json) is gone"
git -C "$L" rm -q --cached docs/bugs/B-1/bug-disposition.json; git -C "$L" -c user.name=t -c user.email=t@t commit -qm r2
expect "no record, no marker, not in HEAD → a pre-0.9.5 bug, listed as before" "$L" "bug B-1 · fixing, cycle 1"

# ---------- inspector ----------
I="$WORK/insp"; repo "$I"
w "$I/AUDIT.md" <<'EOF'
# AUDIT.md — demo

## Audit Topics

| # | Status | Topic | Priority | File | Notes |
|---|--------|-------|----------|------|-------|
| 1 | Approved | Security | High | audits/security/security-audit.md | Approved 2026-11-01 |
| 2 | Draft | Player / Media | High | audits/player-media/player-media-audit.md | |
| 3 | Pending Breakdown | Networking | Medium | Not created yet | |

Other text
EOF
echo "# CLAUDE.md — demo" >"$I/CLAUDE.md"
expect "docs/project missing → stage 1 approval" "$I" "project analysis done, project docs not finished · next: your step — /inspect-approve"
mkdir -p "$I/docs/project"; for p in overview components patterns integrations; do echo x >"$I/docs/project/$p.md"; done
# no capabilities.md (older knowledge model): stage 2 still complete → goes on to the topics
expect "Draft topic → review + /inspect-approve" "$I" "audit topic Player / Media · drafted, waiting for your review (1/3 topics approved) · next: your step — review audits/player-media/player-media-audit.md, then /inspect-approve"
sed -i.bak 's/| Draft |/| Approved |/' "$I/AUDIT.md"
expect "pending only → /inspect-topic" "$I" "audit topics in progress (2/3 approved) · next: /inspect-topic"
sed -i.bak 's/| Pending Breakdown |/| Approved |/' "$I/AUDIT.md"
expect_none "all approved → silent" "$I"
w "$I/AUDIT.md" <<'EOF'
# AUDIT.md — demo
no table
EOF
expect "unparseable AUDIT.md → /inspect-status" "$I" "next: /inspect-status"
I2="$WORK/insp2"; repo "$I2"; echo "# My own audit" >"$I2/AUDIT.md"
expect_none "hand-written AUDIT.md (no inspector) → ignored" "$I2"

# ---------- ono-plugin-qa ----------
Q="$WORK/ws/app-qa"; repo "$Q"
w "$Q/login/test-plan.md" <<'EOF'
# Test plan

```yaml
feature: login
status: draft # draft | approved — flip via /approve-qa-test-plan, never hand-edit
approved_by: # set by /approve-qa-test-plan
```
EOF
expect "plan draft → /approve-qa-test-plan (human)" "$Q" "test plan login · draft, waiting for QA approval · next: your step — /approve-qa-test-plan login"
sed -i.bak 's/^status: draft/status: approved/' "$Q/login/test-plan.md"
expect "approved → coverage" "$Q" "test plan approved, coverage not checked · next: /check-qa-coverage login"
echo "---" >"$Q/login/coverage-report.md"
expect "coverage → register build" "$Q" "coverage checked, no build registered · next: /register-build login"
mkdir -p "$Q/qa-ledger/builds" "$Q/qa-ledger/scopes/feature" "$Q/qa-ledger/runs"
echo '{"build_id":"b1","kind":"build.registered","related_scopes":["feature:login"]}' >"$Q/qa-ledger/builds/b1.json"
expect "build → set scope (human)" "$Q" "build registered, QA scope not set · next: your step — /set-qa-scope login"
echo '{"field":"surfaces","kind":"context.set","value":["ios"]}' >"$Q/qa-ledger/scopes/feature/login.jsonl"
expect "scope → functional run" "$Q" "scope set, functional run not finished · next: /record-execution login"
printf '%s\n' '{"kind":"run.opened","scope":"feature:login"}' >"$Q/qa-ledger/runs/functional-20261108T100000Z-aaaaaaaa.jsonl"
expect "open run is not finished" "$Q" "functional run not finished"
echo '{"kind":"run.closed"}' >>"$Q/qa-ledger/runs/functional-20261108T100000Z-aaaaaaaa.jsonl"
expect "closed run → /qa-readiness" "$Q" "testing in progress · next: /qa-readiness login"
w "$Q/readiness/feature/login.md" <<'EOF'
---
verdict: NOT_READY
signoff_status: none
---
EOF
expect "NOT_READY → /qa-readiness" "$Q" "testing in progress, last readiness NOT_READY · next: /qa-readiness login"
sed -i.bak 's/NOT_READY/READY/' "$Q/readiness/feature/login.md"
expect "READY, not signed → /qa-signoff (human)" "$Q" "readiness READY, not signed off · next: your step — /qa-signoff login"
sed -i.bak 's/signoff_status: none/signoff_status: valid/' "$Q/readiness/feature/login.md"
expect_none "signed off → silent" "$Q"
# Workspace file: QA repo found from the code repo next to it.
C="$WORK/ws/app"; repo "$C"
w "$WORK/ws/.claude/qa-workspace.json" <<'EOF'
{"codeRepoPath": "app", "qaRepoPath": "app-qa"}
EOF
sed -i.bak 's/signoff_status: valid/signoff_status: stale/' "$Q/readiness/feature/login.md"
expect "QA repo via ../.claude/qa-workspace.json" "$C" "ono-plugin-qa · feature login · readiness READY"
expect_none "code repo without workspace file → no QA lines" "$WORK/dev" "ono-plugin-qa"

# ---------- removed plugins (spec-team-toolkit, matrix-qa-plugin) are not read ----------
X="$WORK/removed"; repo "$X"
w "$X/docs/specs/login/spac_login.md" <<'EOF2'
**Status:** 🟡 DRAFT
EOF2
echo '{"projectId":"p","paths":{"lldDir":"qa/lld","testCasesDir":"qa/test-cases"}}' >"$X/matrix-qa.config.json"
w "$X/qa/lld/login.md" <<'EOF2'
# LLD login
EOF2
expect_none "spec drafts and Matrix QA LLDs → nothing listed" "$X"

# ---------- global behaviour ----------
M="$WORK/many"; repo "$M"
for n in 1 2 3 4 5 6 7 8 9 10; do fa "$M" "f$n" proposed; done
o="$(PG_RESUME_MAX=3 "$RS" "$M")"
[ "$(printf '%s\n' "$o" | grep -c '^- ono-mobile')" = 3 ] && ok || bad "PG_RESUME_MAX caps lines" "$o"
case "$o" in *"… and 7 more"*) ok ;; *) bad "overflow line" "$o" ;; esac
[ -z "$(PG_RESUME=off "$RS" "$M")" ] && ok || bad "PG_RESUME=off disables"
expect "subfolder → repo root is scanned" "$M/docs" "feature f1"
o="$("$RS" "$WORK/nope" 2>&1)"; rc=$?
[ -z "$o" ] && [ "$rc" = 0 ] && ok || bad "missing dir → silent exit 0" "$o rc=$rc"
o="$(cd "$M" && CLAUDE_PROJECT_DIR="$M" "$RS" 2>&1)"; case "$o" in *"feature f1"*) ok ;; *) bad "CLAUDE_PROJECT_DIR default" "$o" ;; esac
err="$("$RS" "$R" 2>&1 >/dev/null)"; [ -z "$err" ] && ok || bad "no stderr" "$err"
# Regression: a relative path once made the upward config walk loop forever (dirname . = .).
( cd "$WORK" && "$RS" many >"$WORK/rel.out" 2>&1 ) & pid=$!
n=0; while kill -0 "$pid" 2>/dev/null && [ "$n" -lt 50 ]; do sleep 0.2; n=$((n + 1)); done
if kill -0 "$pid" 2>/dev/null; then kill "$pid" 2>/dev/null; bad "relative path finishes (hung > 10s)"
else case "$(cat "$WORK/rel.out")" in *"feature f1"*) ok ;; *) bad "relative path → same result" "$(cat "$WORK/rel.out")" ;; esac; fi

echo
echo "resume-state.sh${PG_TEST_CRLF:+ (CRLF documents)}: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ] || exit 1
[ -n "${PG_TEST_CRLF:-}" ] || PG_TEST_CRLF=1 "$0"
