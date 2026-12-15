# Dev Plugin 0.9.5 × Guardian — compatibility assessment

Answer to Yagil's "Dev Plugin 0.9.5 — Platform Guardian Integration Contract & Release Coordination" (2026-12-08) and `docs/guardian-integration.md` § 11 in PR #70. Reviewed at PR #70 head **`0006862`** (two Windows commits after the `b6478cb` the document names; all 8 CI checks green) against Guardian 0.8.5 (`master`) and Guardian 0.9.0 (this release).

**VERIFIED** = run here against the real plugin code (0.9.5 RC and 0.9.4 `main`, Node 24.18) or read in Guardian's source. **ASSUMPTION** = not run; says what would confirm it.

## 1. What Guardian touches in the dev plugin

| Guardian part | Dev plugin contract | 0.9.5 impact |
|---|---|---|
| Session start — `scripts/resume-state.sh` | reads `docs/bugs/<key>/` plans, task state, verification, review, handoff | **changed** — closed bugs (DEV-22) |
| Commit guard — `hooks/pre-tool-use.sh` | which plugin files go into a commit (`routing/committed-artifacts.json`) | **changed** — new records; commit boundary |
| Write guard — `hooks/write-guard.sh` | — (protected branches only) | **new** — helper-only files and plan fields |
| Closer — `scripts/dev-plugin.sh readiness` | `pr-readiness.ts check --contract 1` (push / PR) | unchanged; `--boundary staged` added for commits |
| Router — `routes.json`, `work-router` | `work-approval.ts approve`, `analyze-bug.ts start`, `feature-flow.ts status` | wording: fingerprint, new decision helpers, outcomes |
| — | `PRE_PR_READY.python`, `regenerate.*`, checkpoint payloads, `pre-pr.ts deps` | **not consumed** (VERIFIED: no reference in Guardian) |

## 2. Findings against Guardian 0.8.5 (VERIFIED on a repo whose BUG-77 was closed by the RC's own `bug-transition.ts apply close`)

1. **Session start offered the closed bug:** `bug BUG-77 · fixing, cycle 1 · next: /implement-task bug:BUG-77 T1`. The plugin itself then refuses (`BUG_CLOSED`), so no control is bypassed — but it violates § 11 D and confuses the developer.
2. **The commit guard held back the new records** (`bug-disposition.json`, `approvals/<fp>.md`) as "not code". Every bug with an approved 0.9.5 plan writes `approvals/`, so every bug PR would then be blocked by the plugin (`REQUIRED_DOCS_NOT_COMMITTED` / `CLOSED_WORK_RECORD_NOT_COMMITTED`) until the developer forced them in.
3. **No commit boundary:** a staged closed-bug change went through with only Guardian's usual "approve the commit?" prompt. The PR boundary (closer → readiness) still blocks it before push.
4. **No human-only gate on the decision helpers** beyond the text rule in `routes.json`.

## 3. What Guardian 0.9.0 does (mandatory changes — all implemented)

| Contract item | Guardian 0.9.0 | Evidence |
|---|---|---|
| § 11 A — tie a state-changing call to the human | Permission prompt ("ask") on `bug-transition.ts apply`, `work-approval.ts approve`, `edit-approval.ts approve / expand`, `qa-handoff-gate.ts approve`, `lifecycle-lock.ts recover`, naming the operation, bug, `--by` and `--reason`. Only a human answers a Claude Code permission prompt. Auto mode shows the prompt too (0.9.3 — the docs: a hook's "ask" goes to the prompt, not to the classifier; 0.9.0–0.9.2 denied it there by mistake). In `bypassPermissions`, `dontAsk` or an unknown mode (hook input `permission_mode`) no prompt is shown, so Guardian **denies** the call. | VERIFIED (tests + real RC paths) |
| § 11 B — allowance | Guardian has no helper allow-list; nothing is blocked. `--fingerprint`, `--task`, `--boundary staged`, `pre-pr.ts deps`, `lifecycle-lock.ts status` pass untouched. Stop operations (`task-state … failed / blocked`, `abandon`, `edit-approval revoke`) are never asked, in every mode. | VERIFIED |
| § 11 B — protected files and fields | Write / Edit denied on `bug-disposition.json`, `approvals/**`, `unapproved/**`, `.git/ono-locks/**` (every branch); edits that add, change or remove a plan's `status`, `approved_*`, `lifecycle_record`, `**Replan decided by:**`, `**History integrity:**` denied (new `status: draft` plans and body edits pass — the analyze-bug flow and the in-place revision are unaffected). Bash `rm` / `mv` / `sed -i` / `>` / `tee` on them denied; `git restore` allowed. | VERIFIED |
| § 11 C — outcomes | `routes.json` `humanOnly.devOutcomes` lists the handling per outcome; any outcome not listed is a stop. The commit check stops on anything but `boundary: "staged"` + `ready_for_commit: true` + no blockers. | VERIFIED |
| § 11 D — session recovery | `resume-state.sh` never lists a closed (cancelled / abandoned / superseded) bug; a vanished record (marker or HEAD) or an unreadable one is listed as a stop. The plugin's own `analyze-bug.ts start` agrees (`BUG_CLOSED`). | VERIFIED |
| § 11 E — commit boundary | Before every `git commit` Claude runs in a repo with lifecycle records: `pr-readiness.ts --boundary staged`; deny on blockers with the plugin's own lines. A commit that stages files itself (`add && commit`, `-a`, paths) is denied: stage, then commit alone. Repos without records skip the check (no delay). Records are on `requiredInPr`. | VERIFIED |
| § 11 G — checkpoints | Guardian does not validate checkpoint payloads, strips no fields and never repairs a refused checkpoint; `routes.json` says the implementing agent retries it. `summary`, `accessibility.noMechanicalCheck` need nothing. | VERIFIED (no checkpoint code in Guardian) |
| § 11 H — Pre-PR dependencies | No change. Guardian reads no `PRE_PR_READY.python` / `regenerate` field. **Optional `deps` in the start report: not adopted** — the plugin already shows it in `/analyze-*`, and its probe can take up to 9 s on Windows at every session start. | VERIFIED |
| Unknown additive fields | Passed through: `dev-plugin.sh readiness` prints the plugin's JSON unchanged; `pr-body` writes only `pr_metadata` fields. | VERIFIED |

## 4. Answers to the eight questions (§ 11 of the contract document)

1. **Human authorization** — yes, for calls Claude makes: the permission prompt is shown on that exact command and only a human answers it; denied where no prompt would be shown. Limits: it proves a human clicked yes on that command, not that the `--by` name is theirs (it is shown to them); Guardian does not log the click (the plugin's record keeps `by` / `reason` / `token`); a developer's own terminal command is outside any hook.
2. **Unknown outcomes / fields** — 0.8.5: the closer pushes only on `ready_for_pr: true`; Guardian 0.9.0 also says "any blocker or unknown outcome → no push" explicitly. Fields are passed through.
3. **Allow-list** — none exists; nothing to change. The new controls are additions (prompt, protected paths), not restrictions on the helpers.
4. **Commit boundary** — yes, implemented as a hook (not just closer text), so it covers every `git commit` Claude runs.
5. **Checkpoint payloads** — Guardian doesn't validate them.
6. **Pre-PR interpreter** — not consumed anywhere in Guardian.
7. **Coordinated release** — needed in order, not simultaneously (§ 6).
8. **Mixed versions** — § 5.

## 5. Mixed versions

| Guardian | Dev | Result | |
|---|---|---|---|
| 0.8.5 | 0.9.4 | today | — |
| 0.8.5 | 0.9.5 | Findings 1–4. The plugin's own gates hold (`BUG_CLOSED`, PR-boundary `CLOSED_WORK_IN_PR`), so no mandatory control is bypassed, but every bug PR is blocked until the records are forced into a commit. **Avoid** — ship Guardian first. | VERIFIED |
| 0.9.0 | 0.9.4 | Nothing new fires (no lifecycle records exist) except the permission prompt on `work-approval.ts approve` / `edit-approval.ts approve`. | VERIFIED (`tests/dev-plugin-integration.sh` on 0.9.4) |
| 0.9.0 | 0.9.5 | Full integration. | VERIFIED (13/13 on the RC) |
| 0.9.0 + a teammate on Dev 0.9.4 in a repo with 0.9.5 records | — | Guardian stops that teammate's commits ("your dev plugin answers only the PR question — update it"). 0.9.4 itself doesn't know closed bugs: `/implement-task` on a closed bug would run there. Guardian no longer offers it, but can't stop a direct request. | VERIFIED (the 0.9.4 answer); ASSUMPTION for the `/implement-task` path (not run) |

**Important for the transition window:** **0.9.4 silently ignores `--boundary staged`** and answers the PR question with `ready_for_pr: true` and no `boundary` field (VERIFIED). A consumer that reads only "ready" would get a false yes. Guardian requires `boundary: "staged"` in the reply. Worth one line in `pr-readiness-contract.md` § Compatibility: "a reply without `boundary` is a pre-0.9.5 PR answer, never a commit answer".

## 6. Release order (proposed)

1. **Dev: bump `.claude-plugin/plugin.json` to `0.9.5` on the RC.** It still says `0.9.4` at `0006862`: Claude Code updates installed plugins by version, so without the bump no employee receives 0.9.5, and nothing can tell the two apart. **Blocker for the Dev release.**
2. **Guardian 0.9.0** first — safe with Dev 0.9.4 (§ 5).
3. Combined validation on the final RC head (§ 7), macOS and Windows.
4. Dev 0.9.5 merged and published.
5. Guardian 0.9.1: `routes.json` `verifiedAgainst` → 0.9.5 (check-routes `--strict`; today 0 errors, 0 drift at `0006862`).
6. Owners apply the managed settings with `autoUpdate` (G4.2) — the shortest possible mixed-version window.
7. Live sessions: Ekaterina (Windows), Guy.

## 7. Combined validation

`tests/dev-plugin-integration.sh <dev-plugin-dir> [node]` — runs locally against any dev plugin checkout, no install. It builds the repo with the plugin's own fixtures and `bug-transition.ts`, then runs Guardian's real hooks and scripts on it. At `0006862`: **13/13** (INT-05, INT-06, INT-09, INT-19, records, decision prompt, vanished record); at 0.9.4: 1/1 (nothing new fires).

| INT | Owner | Where |
|---|---|---|
| 05, 06, 09, 17, 19 | Guardian + Dev | `tests/dev-plugin-integration.sh` + Guardian CI (fake plugin) |
| 01, 02, 03, 04, 07, 08, 14, 18 | Dev (helpers) + Guardian (prompt) | Dev suites for the outcome; Guardian CI for the prompt; **live** for the human in the loop |
| 10, 11, 12, 13, 15, 16, 20 | Dev only | Dev suites — Guardian is not involved |
| all of 01–09 on Windows | both | Ekaterina's live session (Git Bash; the commit check runs `node` from the hook) |

## 7a. Not covered / open (honest limits)

- A developer's own `git commit` in the terminal is outside every hook (the contract says so too). The PR boundary still catches it.
- Writes by other programs (an IDE, a script) and `git checkout <older commit> -- <record>` aren't blocked; the plugin's hash chain detects a broken or rolled-back record.
- A helper call whose script name is in a variable, a glob or `xargs` can't be read by a pattern — no prompt (Yagil's 0.9.5 review: kept as a limit; refusing every such command would block normal ones). Claude's normal form (`node "<path>/scripts/bug-transition.ts" apply …`) is read, also across line breaks, `;`, `|`, quotes and case.
- ~~Hook timeout lets the commit through unchecked~~ — fixed in 0.9.1: the check has its own deadline (50 s from the hook's start, `PG_COMMIT_CHECK_BUDGET`) inside the hook's 60 s; out of time → the commit is denied with "retry once". Left: if the hook itself is killed before that (machine frozen), Claude Code still treats it as a non-blocking error.
- Two Bash calls run in parallel can change the index between the check and the commit (kept as a limit: a hook can't make check + commit atomic; the PR boundary still checks the result).
- `permission_mode` values are read from the hook input; a future mode name fails closed (deny).
- The decision prompt is Claude Code's; something set up to answer prompts for the employee answers this one too, in every mode: a [mod](https://code.claude.com/docs/en/permissions.md) handling `tool.check` (only in setups without managed settings or a Team / Enterprise login) or another plugin's PermissionRequest hook. Not new in 0.9.3 — auto mode adds no path of its own (independent review, 2026-12-15).
- An independent review (2026-12-08) found 6 groups of bypasses / false blocks before release; all fixed and tested (CHANGELOG 0.9.0).
