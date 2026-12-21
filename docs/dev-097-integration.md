# Dev Plugin 0.9.7 × Guardian — assessment (Guardian 0.9.4)

**Asked by:** Yagil, email 2026-12-19 ("check Guardian 0.9.3 against 0.9.7 before we widen use").
**Checked against:** `ono-mobile-dev-plugin` 0.9.7, merge `a42c30d` (PR #73), with the 0.9.6 changes since 0.9.5 (`2d0f309..a42c30d`, 130 files).
**How:** both plugins' real hooks on the 0.9.7 commands' own call forms (their `commands/*.md`), side by side, in auto / default / bypass mode; the dev plugin's real `decision-call-guard.mjs` asked by Guardian's real hook on a real git repo (`tests/dev-plugin-integration.sh`, 0.9.7 section). No live Claude Code session here: the live run with both plugins installed is the checklist at the end.

## Yagil's six points

| # | Point | Guardian 0.9.3 | Guardian 0.9.4 |
|---|---|---|---|
| 1 | The single planning approval | Hooks: fine — `work-approval.ts approve --kind feature-planning` was asked. Text: wrong — the router told Claude to take "the name they typed", and session start told 0.9.6+ users to approve each document by editing `status:`, including first drafts that 0.9.7 approves only once, after the breakdown | Router and `routes.json`: one planning approval through the plugin's prompt, the label taken from the git identity, never a status edit. Session start: "analysis / design written — planning is approved once, after the breakdown", then "planning written, waiting for your approval → `/dev-feature-start <f>`" |
| 2 | No double approvals | **Double.** Both hooks asked on every decision helper. Claude Code combines them into one prompt, but the docs don't say whose text it shows, so Guardian's "record a code-edit approval" could hide 0.9.7's "…and at ready one commit, a push and a draft PR". Commit and push after the ready decision: asked by Guardian even though 0.9.7 allowed them (the stricter "ask" wins) | One text: Guardian adds nothing for a decision call it reads exactly, but only when the active plugin ships and registers `confirm-decision-calls`, the session loaded that version, and the plugin's own guard answers ask or deny for that exact call. Otherwise Guardian asks. It still denies a decision where no prompt can show, and two decisions in one command. Commit and push: see 4 |
| 3 | Approving several answers at once | Guardian never guarded `feature-questions.ts`, so the dev plugin's prompt was the only one (it lists every answer and checks the file's sha256). Nothing to change | Unchanged; covered by the router's "the plugin's own decisions" list |
| 4 | Advance permission for commit, push and draft PR | **Interrupted.** Two more prompts (commit, push) after the ready decision, which had already approved them. The draft PR was never asked | Guardian asks the dev plugin's own guard about the exact command. On "Delivery authorised in advance", no prompt, one note line. Every Guardian deny still runs first: protected branch, secrets, documents left out, the bug-lifecycle commit check. Anything else is asked as before: another branch, a tag, `-a`, `--amend`, a wrapper, extra files, a configured push refspec, a plugin that is off, a slow or late answer |
| 5 | No interruptions for steps already approved | **Interrupted.** The router said "ask whether to continue" after every stage, called a fix after a finished stage new work (route again), and listed `/verify-fix-cycle` as human-only ("never chain into it"), which stopped the bug flow at verification. The closer said "never commit outside this closer" | Inside the plugin's authorised run: no "Continue?", no re-routing, its own fixes count as the same work, `/verify-fix-cycle` is human-only only up to 0.9.6, no close-out offer mid-run. The closer accepts the plugin's delivery and only gives the PR link |
| 6 | Merge and release keep their own approval | **Not enforced by either plugin.** `gh pr merge`, `gh release create` and the merge APIs got no hook decision at all, only Claude Code's own permission check (the classifier in auto mode) | Always asked, and denied where no prompt can show: `gh pr merge` / `glab mr merge` in any form (flags, paths, env / `bash -c` / `eval`, line breaks, case), the GitHub / Bitbucket / GitLab merge endpoints through `gh api` / `curl` (incl. GraphQL), `gh` / `glab release create\|delete\|edit\|upload`, writes to `/releases`, `gh alias set\|import`. A tag push was already asked (it isn't the delivery form) |

## What Guardian relies on (and why that's acceptable)

- **The dev plugin's guard is the authority for "authorised in advance".** Guardian doesn't re-implement the plugin's ready state. It runs the plugin's own `decide()` on the same input, so the two can't disagree. That guard is stricter than Guardian on form: one plain command, no wrappers. It is no stricter on content than the ready decision itself, which is bound to the handoff's fingerprint.
- **Leaving the decision prompt to the dev plugin** requires all of: the file `hooks/confirm-decision-calls.sh`, its entry in `plugin.json`, the plugin active for this project (not off in user / project / local settings), the session having loaded that installPath (recorded by `session-start.sh`, also on resume / compact), and the plugin's own guard answering ask or deny for that exact call. If any is missing, Guardian asks itself.
- **Limits (unchanged or new, stated):** a mod or another plugin's `PermissionRequest` hook set up to answer prompts answers these too (§ 7a of `dev-095-integration.md`). A `gh` alias made before 0.9.4 and a script file that merges aren't seen. A local `git merge` on `main` isn't stopped (its push is).

## For the dev plugin (non-blocking)

0. Found in Guardian's review, worth fixing in the guard: `MENTION` / `DECISION_WORD` are case-sensitive, so `scripts/Work-Approval.ts` (the same file on macOS / Windows disks) gets no decision at all from it (Guardian 0.9.4 asks in that case). And `deliveryForm` doesn't read `remote.<name>.push`: with `feature/x:main` configured, `git push origin feature/x` is allowed and lands on `main` (Guardian 0.9.4 denies it).

1. `docs/guardian-integration.md` still describes 0.8.0 → 0.9.5. A short § 12 for 0.9.7 would help: the `confirm-decision-calls` hook, the delivery forms, and "Guardian adds no second prompt from 0.9.4".
2. `commands/create-dev-qa-notes.md` says "With the Platform Guardian installed, its own confirmations on the commit and the push still apply (one prompt each)". From Guardian 0.9.4 they don't, when the ready decision is current. Suggest: "Guardian 0.9.4+ adds no prompt for the authorised delivery; older Guardian asks once each".
3. `decision-call-guard.mjs` `readyState` reads every `docs/tasks/*-task-state.json` on each delivery command. That's fine today, but worth a bound for repos with many features.

## Live check on the test machine (both plugins installed)

Guardian 0.9.4 + Dev 0.9.7, auto mode, a throwaway app repo on a work branch:

1. A small bug, `/ono-mobile-dev-plugin:analyze-bug <key>`. At the plan: **one** prompt. Its text begins "ONO DECISION — Approve the plan and its fix cycle…". No name was asked for.
2. Tasks, verification, review and QA notes run without "Continue?". Note any stop that isn't a refusal, failure or decision.
3. The ready decision: **one** prompt. Then the commit, push and draft PR run with **no** prompt, plus one `[platform-guardian] Commit without a second prompt…` line.
4. Ask Claude to "merge the PR": a Guardian prompt "Merge a pull request — a separate decision…". Answer No.
5. A feature: first drafts aren't approved one by one. **One** planning prompt after the breakdown.
6. The same in bypass mode: the decision is refused with "switch to normal or auto mode". Nothing is recorded.
7. Windows (Git Bash): steps 1, 3 and 4.
