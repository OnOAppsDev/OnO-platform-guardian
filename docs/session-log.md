# Session Log — Platform Guardian

---

## Session 32 — 2026-12-30 — Dev Plugin 0.9.10 checked → Guardian 0.9.7 released

- Yagil released Dev 0.9.10 (`d0737cf`: Execution Blocks, Jira read from origin's reviewed commit, heredoc delivery commits, merge-detection fixes) and asked for the compatibility update + Windows test. His 44/45 reproduced: the one difference was our heredoc expectation. His notes for Guardian (block decision, routine helpers, `verification-B<n>.md` stays out) checked against our rules and the dev code: correct.
- Found here, not in his notes: `resume-state.sh` read the breakdown's `B<n>` rows as tasks (wrong counts, a finished feature stuck on `/implement-task <f> B1`). 0.9.7 (PR #81, tag + release, master = 0.9.7): block rows skipped (planHeadings-style headings, comments stripped); a block not `status: passed` → `/verify-block`; a task in a block → `/implement-task <f> B<n>`; routes.json knows the block commands + outcomes; the `jira` ask kept (docs say 0.9.10 reads origin's commit).
- Verified: integration 55/55 on 0.9.10, 48/48 on 0.9.9 (0.9.10 checks chosen by version); resume-state 88 → 111, every mutant caught; check-routes `--strict` 0/0; CI 4/4. The independent review found 9 issues, the top one: a verification file counted as "verified" by presence, but `/verify-block` writes it as `incomplete` first. All fixed or written down as limits.
- Side task for Tom's presentation (31 Dec): 18-slide plan deck `~/Downloads/2026-12-31-guardian-departments-intake-plan.pdf` (Marketing + Engineering requests through an assumed Requirements Hub, Figma versions, a Q&A thread per requirement, QA + release notes to testers via `yesqa`, Bitbucket OnOApps/yesqa, private). Plan only, no Guardian change. Tom's rule: no "—" in deliverables, commas instead (memory `no-em-dash-use-commas`).
- Emails final in `~/Downloads/2026-12-30-email-yagil-dev-0910-guardian.md` and `…-email-ekaterina-windows-0910.md` (7 steps, replaces the 0.9.9 test); Tom sends them.
- **Process improvement:** when Guardian reads another plugin's record to decide "done", read the status the plugin writes in it, never the file's presence; check where in the flow the plugin first writes that file (here: before the checklist is walked).
- **Next session:** Ekaterina's Windows results (0.9.7 + 0.9.10); Yagil's 0.9.11 (analysis quality, Ekaterina's feedback); if the intake plan is approved in the meeting, scope Phase 0/1 (read-only Hub intake).

---

## Session 31 — 2026-12-29 — Dev Plugin 0.9.9 checked → Guardian 0.9.6 released

- Merged PR #78 (session 30 log). Its macOS job had twice "failed" at 15 min with no steps and no log: no runner was assigned (queue), not code. The third run passed in 4.5 min.
- Yagil released Dev 0.9.9 (`ca28c3a`: Bug Intake, Bug Discovery, Dependency Integrity, Jira write confirmations, RC-F1) and wrote "no Guardian change needed". Reproduced his 38/39: the one difference was our test expecting the old RC-F1 ask. A release was still needed: check-routes `--strict` drift, `discoveries.json` required by dev readiness but kept out by our commit guard, and the `jira` key in `.platform-guardian.json`, which the dev plugin reads from the working tree.
- 0.9.6 (PR #79, tag + release, master = 0.9.6): `verifiedAgainst` 0.9.9; `discoveries.json` in `requiredInPr`; write-guard asks when Claude changes `.platform-guardian.json` → `jira` (denied in bypass / dontAsk and on main / master; read like `JSON.parse`); bugs sent back to QA shown as "waiting for their answer". Integration 45/45 on 0.9.9, 39/39 on 0.9.8; write-guard 106 → 130, resume-state 83 → 88, pre-tool-use 435 → 440, mutation-checked.
- The independent review found 8 issues: the `discoveries.json` gap (missed because I copied the dev doc's allowlist claim), main asked instead of denied, 4 ways around the `jira` reader, CRLF edits. All fixed; shell writes / symlinks stay a written-down limit.
- Emails final in `~/Downloads/2026-12-29-email-yagil-dev-099-guardian.md` (read `jira` from the committed file, heredoc commit form, merge-check order, his doc's allowlist claim) and `…-email-ekaterina-windows-099.md` (Windows field test, 6 steps). Tom sends them.
- **Process improvement:** when another plugin's doc says "Guardian already covers X", check X against Guardian's own rule for that exact path (`requiredInPr` vs stays-out), never only that the path is listed.
- **Next session:** Ekaterina's Windows results (0.9.6 + 0.9.9); Yagil's reply / Dev 0.9.10 (Boris: task splitting, re-checks; duplicate-search refresh).

---

## Session 30 — 2026-12-22 — Dev Plugin 0.9.8 checked → Guardian 0.9.5 released

- Merged PR #75 (session 29 log). Yagil released Dev 0.9.8 (`fbd49eb`: P0-1 helper case, P0-2 push destination from git config, merge / release ask in the dev plugin) and wrote "no Guardian release needed". His 33/35 reproduced: both differences were our fixture (no `origin`; `Bug-Transition.ts` now denied by his guard).
- A release was needed: CI / the drift job run `check-routes --strict` (0.9.8 on main → every build red), and the independent review found that 0.9.8 asks merge-only (merge checked first, also a merge only mentioned in `--reason`) while Guardian stood down on any dev ask, so one prompt never named the decision.
- 0.9.5 (PR #76, tag + release, master = 0.9.5): Guardian stands down only on a dev deny or an ask starting "ONO DECISION —"; any other dev ask on a decision command (incl. `feature-questions` / `bug-verification record`) is denied; decision + merge / release / alias in one command denied with any dev version. pre-tool-use 415 → 435, mutation-checked; integration 39/39 on 0.9.8 and 0.9.7; three reviews, all findings fixed.
- macOS CI was cancelled at 15 min twice, and master the same way at the same time (runner, not code); the next run passed in 6 min. CI's test step now has a 12-min timeout so a stall keeps its log. Locally, `pgrep "sleep 20"` in pre-tool-use trips on other sessions' loops (not CI).
- Email to Yagil (0.9.9: decision checks before merge, merge only at a command start, RC-F1 hits most deliveries because of the default Co-Authored-By trailer, readyState's 200-file slice) in `~/Downloads/2026-12-22-email-yagil-dev-098-guardian.md`; Tom sends it. Open: the Windows live run (step 7) with Guardian 0.9.5 + Dev 0.9.8.
- **Process improvement:** when Guardian trusts another plugin's answer, key on what the answer is about (its decision summary), not on its kind; ask "what exactly is Guardian trusting here?" before the first fix (memory `delegate-on-answer-not-presence`).
- **Next session:** Windows live run results; Yagil's reply / Dev 0.9.9 (RC-F1 and the merge-check order) → integration test against it.

---

## Session 29 — 2026-12-21 — Dev Plugin 0.9.7 checked → Guardian 0.9.4 released

- Yagil's six points on Dev 0.9.7 (autonomous flows): 0.9.3 double-asked every decision, re-asked the commit / push the ready decision had already authorised, stopped the run (router "Continue?", `/verify-fix-cycle` human-only), and nothing guarded `gh pr merge` / releases. Assessment per point: `docs/dev-097-integration.md`.
- 0.9.4 (PR #74, tag + release, master = 0.9.4): Guardian stands down on a decision only if the session loaded that dev version and its own guard asks/denies the exact call. The authorised delivery skips the prompt on the guard's "Delivery authorised" answer. Merge / release / `gh alias` are always asked, push refspecs count, router / resume lines match 0.9.6 / 0.9.7.
- Verified: run-all green (pre-tool-use 306 → 415), integration 35/35 against real 0.9.7 guard code, 20 mutants caught. The independent review found 5 issues and all were fixed, including `Work-Approval.ts` getting no prompt from either hook and a refspec sending an "authorised" push to `main`.
- Tom gave a standing OK: merge every PR I make once CI is green and release, review still first (memory `official-release-tag`). Email to Yagil (incl. the two guard bugs for his side) in `~/Downloads/2026-12-21-email-yagil-dev-097-guardian.md`; Tom sends it.
- Open: the live run with both plugins installed (7 steps, end of `docs/dev-097-integration.md`) on Guy's / Ekaterina's machine, Windows included.
- **Process improvement:** when Guardian hands a check to another plugin, it keys on that plugin's actual answer for the exact input, not on its files being present (memory `delegate-on-answer-not-presence`).
- **Next session:** results of the live 0.9.4 + 0.9.7 run; Yagil's reply (guard case-sensitivity, refspec, guardian-integration § 12).

---

## Session 28 — 2026-12-15 — Auto-mode approval block removed → Guardian 0.9.3

- Raz (and others) reported being asked at every approval to switch from auto to normal mode. Traced to Guardian, not the dev plugin: `hooks/pre-tool-use.sh` denied every decision helper in auto mode since 0.9.0, and the router told Claude to ask for Shift+Tab.
- The 0.9.0 premise was wrong. The Claude Code hooks docs ("PreToolUse `ask` decisions in auto mode") say a hook's "ask" goes to the permission prompt in auto mode, not to the classifier. Checked against a local copy of the docs, not only the subagent's summary.
- 0.9.3 (PR #71, tag + release): auto → ask; bypass / dontAsk / unknown still deny ("switch to normal or auto mode"). Router text, `docs/dev-095-integration.md` (§ 11 A, § 7a: unmanaged mods or another plugin's PermissionRequest hook answer any prompt — existing limit) updated. pre-tool-use 305/306 (the 1 = a "sleep 20" from another session on this machine), mutation-checked both ways, integration 14/14 on Dev 0.9.5 (needs Node 24 as 2nd arg). Independent review: nothing blocking. First macOS CI run was cancelled at 15 min; rerun passed in 6m49s.
- Yagil's 0.9.6 branch (DEV-16 B1–B3a, DEV-41 open questions, DEV-46/47 CRLF) noticed but left alone on Tom's request. Team note in `~/Downloads/2026-12-15-guardian-0.9.3-team-note.md`; Tom sends it.
- **Process improvement:** a guard that denies because "Claude Code doesn't do X" cites the docs section in its comment before release — 0.9.0's untested assumption cost every auto-mode employee a mode switch per decision for a week.
- **Next session:** feedback on 0.9.3 from the team; early read of Dev 0.9.6 (PR #71 in the dev repo) for `resume-state.sh` / router changes; Ekaterina's Windows results.

---

## Session 27 — 2026-12-09 — Dev 0.9.5 merged; Guardian 0.9.1 and 0.9.2 released

- Yagil's final 0.9.5 RC (`d2af711`) was merged by Tom before the planned Windows session (the "RC, do not merge" title was missed). Checked after the merge: only version stamps since `0006862`, `tests/dev-plugin-integration.sh` 13/13, check-routes 0/0. Kept it (a revert would be another release to everyone); Windows moves to a post-release check.
- 0.9.1 (PR #68, tag + release): `verifiedAgainst` 0.9.5; the commit check has its own deadline (denies, never an unchecked commit); the approval prompt's "Exactly:" line via `scripts/helper-call.awk`, read the way each helper parses its args, values only for a plain call; one decision per command; decisions with an unseen subcommand are asked (were silent in 0.9.0); closer saves chat-only open questions (Boris). Three independent reviews each found real gaps — all fixed, 226 → 290 checks, mutation-checked.
- Right after release: the dev plugin's own commands write `"${CLAUDE_PLUGIN_ROOT}/scripts/…"`, which 0.9.1 reads as "can't read" → warning instead of values on every real call. Fix = 0.9.2 (PR #69, tag + release, 299 checks).
- Boris's open-questions proposal → Yagil for 0.9.6 (backlog). Emails to Yagil, Boris, Ekaterina final in `~/Downloads/2026-12-09-email-*.md` (shown in chat), ready to send.
- **Process improvement:** test a feature that reads another plugin's calls against that plugin's documented call form (its command files), not only hand-written test calls — memory `test-real-call-forms`.
- **Next session:** Ekaterina's Windows results (8 steps); Yagil's reply + DEV-16 contracts; Boris's proposal forwarded to Yagil if not done.

---

## Session 26 — 2026-12-08 — Dev Plugin 0.9.5 contract reviewed against the RC → Guardian 0.9.0

- Yagil's 0.9.5 integration contract (PR #70 @ `0006862`) checked against the real RC on a repo whose bug was closed by its own `bug-transition.ts`: Guardian 0.8.5 offered the cancelled bug at session start, held `bug-disposition.json` / `approvals/` out of every bug commit, and had no commit boundary. Also found: 0.9.4 silently ignores `--boundary staged` and answers `ready_for_pr: true`; the RC's `plugin.json` still said 0.9.4.
- 0.9.0 (PR #66, tag + release): closed bugs never offered; `--boundary staged` before every commit in repos with lifecycle records (fails closed, self-staging / unplaceable commits refused); permission prompt on every decision helper (denied in auto / bypass / dontAsk); records and plan approval lines protected; records on `requiredInPr`. 1,180 checks green; `tests/dev-plugin-integration.sh` 13/13 on the RC, 1/1 on 0.9.4.
- Independent review found 6 groups of bypasses / false blocks (separators, mid-line plan edits, path case / `..`, folder deletion, redirects as paths, aliases / `cd $VAR`) — all fixed and tested; remaining limits in `docs/dev-095-integration.md` § 7a.
- Yagil agreed to everything: bumps 0.9.5 in final prep, adds the "no `boundary` = never a commit answer" line, accepts the release order. DEV-16 (feature approvals: FA / DD / Dev Plan / TB, fingerprint chains, code-edit gates) moved to 0.9.6; Guardian requirements come after his implementation.
- **Process improvement:** command-matching guards start with the list of invocation variants as tests, before the regex (memory `pattern-guard-variants-first`).
- **Next session:** Yagil's final 0.9.5 RC → `tests/dev-plugin-integration.sh` on it, Ekaterina's Windows session, then Guardian 0.9.1 (`verifiedAgainst` 0.9.5).

---

## Session 25 — 2026-12-02 — Alex's old-commit block → 0.8.4; Dev Plugin 0.9.4 approved → 0.8.5; DEV-16 answers

- 0.8.4 (PR #63, tag + release): Alex checked out an Oct 26 commit to see if a player bug already existed, and the inspect gate blocked everything (even "report a bug") until the manager sentence. `on-central` is no longer gated: one ℹ️ line, and a detached HEAD behind central gets an info line instead of the merge alarm. An independent review found that a branch which *deleted* the inspection would also pass, so `on-central` now needs a complete central inspection and a checkout that doesn't contain the commit that added `AUDIT.md`. 1,054 checks + 12 new, both guards mutation-checked.
- Dev Plugin 0.9.4 (PR #69 @ `aa195c8`) independently reviewed and approved on GitHub: DEV-12 / DEV-17 / DEV-18 verified by running the hooks (186,536 file names, bash vs TS: 0 differences), the surviving mutation is equivalent. Non-blocking for 0.9.5: `.env-production` / `.env_local` / `.envrc.local` no longer treated as env files. The user merged it; 0.8.5 (PR #64, tag + release) verifies Guardian against it (check-routes 0/0).
- Guy (yestv_aos, 0.9.3): DEV-15 and the fingerprint fix confirmed; the remaining platform question (routing freshness after `.platform-guardian.json` / `.gitignore` / version bumps) is Yagil's, separate release.
- DEV-16 (0.9.5) answers drafted: helper allowance yes; approval-vs-continue is instruction-only today; `resume-state.sh` reads `status` directly → wants `feature-flow.ts status --all`; proposal: a dev-plugin UserPromptSubmit hook records the human's typed approval, and the helper refuses without it. Four emails in `~/Downloads/2026-12-02-email-*.md` (Yagil ×2, Alex, Guy) for the user to send.
- Repo tidy: no open PRs, all local branches were in `master` and are deleted; 44 merged branches remain on GitHub (left on purpose, not asked).
- **Process improvement:** when changing what Guardian does in a reported situation, walk the reporter's exact case through every message Guardian would show (gate, session start, opener steps), not just the hook that misbehaved: the reviewer found the opener still offered "merge develop" on Alex's commit (memory `walk-reporter-case-end-to-end`).
- **Next session:** Yagil's reply on DEV-16 (contract: `approval_request`, the typed-approval record, `status --all`) → prepare Guardian against his 0.9.5 branch; Alex's confirmation on 0.8.4.

---

## Session 24 — 2026-11-29 — Yes client deck; Alex's develop report → 0.8.3 (warn, don't block, on the central branch)

- Client deck for Yes, built new (the Nov 11 team intro was out of date: six plugins, old close flow): `~/Desktop/OnO-Platform-Guardian-Yes.pptx` + PDF + speaker notes, 12 slides, incl. "Claude is the pilot, not a dependency" (Codex / Cursor share skills, hooks, AGENTS.md, MCP). English checked with LanguageTool, no dashes, every claim made specific (e.g. "1,000+ automated checks before every Guardian release"), credit to Yagil; the Hebrew version was dropped by the user.
- Alex (`yes_plus_mobile_android`) debugged on `develop` and switched branches five times in an hour so Claude could edit; uncommitted changes moved with him, so the write block protected nothing. My first reading ("he doesn't want a branch") missed that the bug and the test run are on `develop`.
- 0.8.3 (PR #61, tag + release): on the central branch, edits go through with one warning per session and repo (`systemMessage` + `additionalContext`, no permission decision, checked in the hooks docs); `main` / `master` stay blocked. Independent review → commit / push wrapped in `bash -c` / `sh -c` / `eval` on a protected branch is now denied (was: ask). 1,049 checks green.
- Sent by the user: the 0.8.3 email to Alex, cc Yagil (the rule from his 0.4.0 review changed; reasoning in `docs/branch-policy.md`).
- Open: Yagil's reaction to the rule change; still open from session 23 (Guy's 0.9.3 result, DEV-16, DEV-12 fix).
- **Process improvement:** when the usual tool for a deliverable is missing (no LibreOffice for the PDF), build it another way before telling the user it can't be done (memory `deliver-dont-stop-at-missing-tool`).
- **Next session:** Yagil's reply on the 0.8.3 rule change and Alex's confirmation on 0.8.3; then Guy's 0.9.3 result / DEV-16.

---

## Session 23 — 2026-11-26/29 — Bug-report versions (0.8.1), Dev Plugin 0.9.3 review, verified against it (0.8.2)

- 0.8.1: Raz's report showed Guardian 0.5.1 / dev 0.7.7 while the session ran 0.7.2 / 0.8.0. `bug-report.sh env` read only the first install entry, so now every entry gets its own line (scope, this repo, running, cache-folder mismatch). An independent review found the Windows-backslash, brace-in-string and relative-folder problems before merge (PR #55).
- Guy on dev 0.9.2: yestv_aos still asked the platform question. The causes were a stale CLAUDE.md fingerprint (fixed by `/inspect-sync`) and `build.gradle:153`'s AAB rename. Raz's "approve in chat" is by design; Yagil plans DEV-16 (bug-flow approval extended to features, 0.9.4) instead of my `/approve`.
- Dev 0.9.3 (PR #68 @ `a25dd9a`), independent review by two agents: DEV-08/09/12/15 verified against 0.9.2. One regression: `.env` anywhere in the path blocks `app.environment.ts` (exit 2). Yagil merged it before my verdict reached him, so it's in 0.9.3.
- 0.8.2: `routes.json` verified against 0.9.3 (check-routes --strict 0/0). The bug flow's own approval (`/analyze-bug` step 9 → `work-approval.ts`) is the named exception to "never flip status" (PR #58). Marketplace PR #6 merged; marketplace PRs for Guardian's entry are now mine to merge.
- Open (Yagil, email 2026-11-29): DEV-12 fix, DEV-15 confirmed in Guy's repo, the cause of the stale fingerprint, the DEV-16 policy, the 0.9.4 list, and Owners applying the managed settings (Raz was several versions behind).
- **Process improvement:** before finalizing a review verdict on another plugin's PR, re-check its state (`gh pr view --json state,headRefOid`); memory `recheck-pr-state-before-verdict`.
- **Next session:** Guy's 0.9.3 result in yestv_aos → forward to Yagil; then Yagil's DEV-16 policy reply → Guardian's "your step" lines.

---

## Session 22 — 2026-11-25/26 — Three releases: CRLF hook fix (0.7.5), inspector freshness (0.7.6), developer setup without QA (0.8.0)

- 0.7.5: Ekaterina confirmed CRLF in every hook of dev 0.9.0 + QA 0.11.0 (guards blocked nothing) → `scripts/hook-eol.sh` fixes installed copies at session start (cache only, atomic rename). Dev 0.9.1 then shipped `.gitattributes` (verified LF).
- 0.7.6: `inspect-status.sh drift` asks Inspector 0.14.0 `freshness --ref <central sha>` (contract v1 checked every call; git-only fallback), once a day per repo, within the time budget. Run against the real inspector (Node 24 via nvm; system node is v20).
- 0.8.0 (Yagil's request, permanent): developer setup = Guardian + Inspector + dev plugin; `ono-plugin-qa` (Magen's, QA team on Macs) dropped from deps. Fixed QA assumptions (`onoQaCommitBlocked`, write-guard exemptions only while the QA plugin is active), write-guard Windows paths, one-time QA PLUGIN notice. His six questions all YES. 1023 checks; PRs #51–#53, tags v0.7.5 / v0.7.6 / v0.8.0.
- Guy's 0.9.0 routing report → dev 0.9.2 (routing freshness, environment words). My `/inspect-sync` advice was wrong (sync never moves `knowledgeHead`); corrected. PR #67 post-merge review: must-fix case-insensitive path bypass in `block-main-branch-changes.sh` → emailed Yagil for 0.9.3.
- Open: marketplace PR #6 (Guardian description: "six plugins" → dev setup) needs the user's merge; Ekaterina (Windows) + Guy (Mac) are validating the dev workflow without the QA plugin on 0.8.0 + dev 0.9.2 + inspector 0.14.0, ahead of Sunday's workshop.
- **Process improvement:** merge approval covers Guardian's repo only; other repos (marketplace) → ask in the PR message (memory `run-git-myself`). Advice to testers about another plugin's command → read its `.md` first (memory `verify-other-plugin-claims`).
- **Next session:** Ekaterina's + Guy's validation results → fix or confirm for the workshop; Yagil's 0.9.3 (case-sensitive path fix) → re-verify routes.

---

## Session 21 — 2026-11-25 — Ekaterina confirms 0.7.4 on Windows; same CRLF hook bug found in the dev + QA plugins

- Ekaterina's reply: on 0.7.3 all 36 Guardian `.sh` files were CRLF (239 CRs in the start hook); on 0.7.4, 0 of 37 and the opener appears. Confirms the missing-opener cause on a real Windows machine; marketplace auto-update delivered 0.7.4 on its own (09:06).
- The `grep -c $'\r'` check I sent her prints 0 in Git Bash; `tr -cd '\r' | wc -c` is right. Guardian's own scripts strip CR with awk / tr / bash and are unaffected (memory `windows-cr-count-command`).
- `autocrlf=true` clones of Yagil's dev plugin (5 hook scripts) and ono-plugin-qa (git-write guard) get CRLF; both run hooks by shebang, so the guards may never start. Reproduced on macOS only; backlog A6.
- No reply yet from Yagil (nothing new after PR #65) or Guy. Two emails written: `~/Downloads/2026-11-25-email-1-ekaterina-…` (thanks + CR count of her other plugins), `…-email-2-yagil-…` (`.gitattributes` for both plugins + version bump).
- No Guardian code change this session.
- **Process improvement:** messages for the user to send are finished emails (To / Subject / body, one file per recipient, also in chat), never "want me to draft…" (memory `ready-to-send-emails`).
- **Next session:** Ekaterina's CR count → forward to Yagil; Yagil's `.gitattributes` + inspector CRLF fix + `freshness --ref`; Guy on 0.9.0 auto-routing.

---

## Session 20 — 2026-11-25 — Windows line endings (0.7.4, released) + Yagil's 0.13.0 / 0.9.0 triaged

- Inputs: Yagil's Inspector 0.13.0 (freshness contract, `/inspect-recheck`, doc headers) and Dev Plugin 0.9.0 (PR #65, single-target routing), Ekaterina's CRLF ticket, drift issue #47. Standing OK from the user: open and merge every Guardian PR myself once CI is green (memory updated).
- Ekaterina's CRLF ticket led to two Guardian bugs. (1) No `.gitattributes`: an `autocrlf=true` install gives the hooks a `bash\r` shebang, so the session-start hook never runs. Reproduced on a clone; very likely the 0.7.1 "no opener" cause, not yet confirmed on Windows. (2) `resume-state.sh` was blind to CRLF documents (42 of 60 checks failed). Both fixed in 0.7.4, along with routes for inspector 0.13.0 (+ `/inspect-recheck`, closes #47) and dev plugin 0.9.0.
- Decided not to adopt the inspector's `freshness` contract yet: it measures the checked-out HEAD (Guardian measures the central branch) and gives a false `REFRESH_RECOMMENDED` on CRLF (reproduced). Asked Yagil for `--ref <rev>` and the CRLF fix.
- Reviews: PR #65 was already merged; independent review found 0 must-fix and 2 should-fix (step-5 reroute dead end, ticket `environment` blocks auto-select), both sent to Yagil. Guardian 0.7.4 review: 0 must-fix, 2 should-fix fixed (the test runs the hook through its shebang; CHANGELOG gives the real error and says a manual update is needed). 934 checks green. PR #48 merged, tag + release `v0.7.4`.
- Sent (by the user): Yagil (CRLF, freshness `--ref`, `.gitattributes` for the dev + QA plugins, the 0.9.x patch), Ekaterina (manual update + CRLF `grep` check), Guy (validate 0.9.0 in `yestv_aos`). Yagil also owns `ono-plugin-qa` (memory).
- **Process improvement:** when an employee reports a Windows bug in another plugin, test Guardian itself under the same conditions (here, an `autocrlf=true` clone). Ekaterina's inspector ticket uncovered Guardian's own missing-opener cause.
- **Next session:** replies: Ekaterina (did the opener appear after the update? the `grep` count), Guy (0.9.0 auto-routing), Yagil (CRLF fix → re-test the Refresh; `freshness --ref` → switch `inspect-status.sh drift`).

---

## Session 19c — 2026-11-24 — Inspector 0.12.0 on Node.js: Guardian follows (0.7.3, released)

- Yagil shipped Inspector 0.12.0 (Bun removed, Node.js only, `scripts/node-preflight.mjs`) and gave five rules. Verified against its source, then 0.7.3: no Bun lines for 0.12.0+; an older inspector without Bun gets "update the inspector" (never "install Bun"); the inspector's preflight decides Node; one shared Node line for the inspector and the dev plugin; nothing when the inspector isn't installed here.
- New `scripts/ono-plugin.sh` (shared plugin lookup; `inspector-runtime` skips turned-off and other-project installs) and `scripts/node-check.sh` (one node process under a watchdog). The gate banner and the opener's TOOLS wording were updated; `routes.json` was re-verified against 0.12.0.
- Review: 0 must-fix, 6 should-fix + 8 nits fixed (opener trigger collision, refresh offer hidden by a dev-only Node line, turned-off / other-project installs). 870 checks green, 6 mutations caught; macOS startup 0.97 → 1.00 s.
- PR #45 merged. First official GitHub release + tag: `v0.7.3`. Message sent to Ekaterina: update the marketplace, restart, retry Refresh Project Knowledge.
- Open: Ekaterina's confirmation (then tell Yagil); 0.7.3 not yet run on Windows.
- **Process improvement:** when a hook gets a new context line, grep the opener skill's triggers for it, so no two triggers match one line. The reviewer caught "Node.js" matching both the update line and the Node trigger.
- **Next session:** Ekaterina's result on 0.12.0 + 0.7.3 → report to Yagil; any feedback on 0.7.2 / 0.7.3.

---

## Session 19b — 2026-11-24 — Central branch asked every session (0.7.2) + two reports triaged

- Guy, `yes_plus_mobile_android`: "develop or master?" every session, even before a read-only PR review (origin/HEAD = master, develop 41 ahead). Guardian's bug. 0.7.2: master with no commits of its own except merges → `develop` (`gitflow`, high); otherwise still asks. The answer is remembered per repo on the employee's computer (`protected-branch.sh answer`, protects at once). A read-only first task gets no git questions; the router settles them before a write intent.
- Side effect, on purpose: in these repos `develop` is now protected (it was a plain work branch under the `master` guess). Called out in the CHANGELOG.
- Guy's second report (`/analyze-bug` asks the platform on every bug, yestv_aos) is the dev plugin's design (`commands/analyze-bug.md` step 5, test 17). Message for Yagil given; only that one is his.
- Review: 2 must-fix (a release merge flipped the verdict to master-high; `origin/develop` overwrote a good answer and was then ignored) + 6 should-fix, all fixed. 822 checks green, 4 mutations caught.
- Open: Yagil on Bun (0.7.1 ticket) and on analyze-bug routing; 0.7.1 / 0.7.2 live on team machines.
- **Process improvement:** a history-based guess needs the release step in its test set. The first rule worked until the team's first release; the reviewer found it, my tests didn't.
- **Next session:** Yagil's answers; feedback from Guy / Ekaterina on 0.7.2.

---

## Session 19 — 2026-11-24 — Windows: Bun warning lost with the whole opener (0.7.1)

- Ticket (Ekaterina, `YesPlusSmartTV`, Windows 11): the inspector stopped with `BUN NOT FOUND`, and Guardian had shown no warning, with no SessionStart report at all. Split: Bun-only is the inspector's design (Yagil, A2); the missing warning is Guardian's.
- Likely cause (not proven on her machine): the start-up hook passed its 20 s timeout, so Claude Code dropped all output. `inspect-status.sh elsewhere` ran up to 3 `git` per remote branch (≤ 200), which is slow in Git Bash. Now one `cat-file --batch-check`: 4.4 s → 0.4 s; hook 7.1 s → 2.2 s on macOS. Alternative cause to ask about: a resumed session (the hook matches only startup|clear).
- 0.7.1: time budget in the hook (`PG_HOOK_BUDGET` 12 s, optional checks skipped and named in `SKIPPED`); opener fallback runs the full hook; the inspector's own Windows Bun command (verified per-user, no admin); no-permission line; no "run it now" refresh offer without Bun. Declined: an extra Bun banner in the gate for `refresh-recommended`.
- 805 checks green, mutation-checked (branch search, budget). Independent review: no must-fix; 5 should-fix/nits fixed (the core before the budget runs git-status once, not twice; one SKIPPED rule; a test that passed without the feature; inherited `SECONDS`; backlog wording). Not fixed (older): once-a-day markers are written even when a timed-out hook loses its output.
- Open: Yagil's side (Bun → Node, or one agreed install command; A2 / A4); confirm on a Windows machine that the opener now arrives.
- **Process improvement:** every script the SessionStart hook calls is now judged by process count, not macOS seconds. Windows Git Bash multiplies each process start, and a timed-out hook loses everything silently.
- **Next session:** Yagil's answer on Bun → adjust the TOOLS line; live check of 0.7.1 on Ekaterina's machine.

---

## Session 18 — 2026-11-22 → 11-23 — Guy's 3 reports (0.6.1), dev plugin 0.8.0 integration (0.7.0)

- 0.6.1 (PR #40): Ono commands come before generic review skills (only where the dev plugin is installed, honest "what ran"), "review A into B" → `/review-code B`, and report-bug shows a draft before writing. Guy's "first message not routed" doesn't reproduce since 0.5.1, but that isn't fully proven.
- 0.7.0 (PR #41) implements Yagil's `docs/guardian-integration.md` §1–§10 for dev plugin 0.8.0. Guardian's pre-PR is removed; the closer queries `ono-pr-readiness` v1 via the new `scripts/dev-plugin.sh` (`readiness` / `pr-body`); teammate PRs go to `/review-pr ‹URL›`; routes and resume lines are updated.
- Policy (approved with Yagil's PR): the dev plugin's planning and review documents are committed with the code (`requiredInPr`), the second exception after inspector outputs.
- Independent reviews: 0.6.1 had 4 must-fix findings and 0.7.0 had 2 (wrong installed entry with several installs; hand-copied PR body), all fixed. 791 checks are green and routes are verified against 0.8.0.
- Open: inspector still 0.11.3 (A4, A2 `winget`); Yagil's live-unverified gates (`/review-pr` fork + guard, real gh / Bitbucket reads); the `next_command` question. Message: `~/Downloads/2026-11-23-yagil-after-dev-plugin-0.8.0.md`.
- **Process improvement:** a value another plugin hands over to be used verbatim (PR body, title, paths) goes through a Guardian script, never copied by the model (memory `verbatim-handoffs-via-script`).
- **Next session:** first real PR through the 0.7.0 closer on a team machine (live gates), then the inspector release (A4 / A2) when Yagil ships it.

---

## Session 17 — 2026-11-22 — Windows bugs, close without forced PR, PR reviews, docs freshness (0.6.0)

- Two Windows bug reports (ekaterina.s, `YesPlusSmartTV`): the dev plugin blocks every write without `jq` (Yagil); the inspector needs Bun, and the repo has no `.ono/repo-knowledge.json` (one `/inspect-sync` by anyone with Bun fixes it for the team). Guardian: OS-aware jq / Bun / Node lines (`winget`), Bun first in the gate banner, a once-a-day manifest line.
- Team feedback: the closer no longer forces commit + PR — nothing to commit when only notes / logs changed, an optional checkpoint commit mid-work, pre-PR + push + PR only for finished work.
- New: PRs waiting for the employee's review at session start (`scripts/review-requests.sh`, `gh`, org members only, sanitized titles, bounded); docs freshness (`inspect-status.sh drift`, git only, measured on the central branch, refresh offered once as its own chore PR — the refresh costs tokens, the check doesn't).
- Two independent review agents: 7 + 5 must-fix findings, all fixed; 702 checks green. Handoff for Yagil (jq on Windows, Bun `winget` line, pre-PR in the dev flow, doc version / date headers, audit re-check, `/review-code --pr`): `~/Downloads/2026-11-22-yagil-handoff-and-guardian-0.6.0.md`.
- Open: Yagil's side (backlog "Waiting on plugin owners"); the team actions in the handoff Part C.
- **Process improvement:** for any check that leads to a team-wide action (a refresh, a PR), decide first *which branch it's measured on*; the reviewer caught that drift on the employee's own branch would have offered refreshes to everyone.
- **Next session:** Yagil's answers → route Guardian to his `/pre-pr`, trim the TOOLS lines his fixes make unnecessary; live test of 0.6.0 on a Windows machine.

---

## Sessions 14–16 (catch-up, written 2026-11-22) — 2026-11-17 → 11-19 — 0.4.2 → 0.5.2

Not logged at the time; reconstructed from the changelog and git history.
- 0.4.2 / 0.4.3 (11-17): routes re-verified against dev plugin 0.7.7 and inspector 0.11.3; opener warns when Node.js is too old for the dev plugin, and explains Matrix QA's "hook failed" lines on a broken Node.
- 0.5.0 (11-17, PR #36): matrix-qa-plugin, matrix-studio and spec-team-toolkit removed from Guardian (Yagil); a one-time ℹ️ line tells employees how to uninstall them; `node_modules/` stays never-committed everywhere.
- 0.5.1 / 0.5.2 (11-18 / 11-19, PRs #37 / #38): a task described after the opener, and every later new task, goes through `work-router` (bug report from Raz, `yestv_aos`).
- **Process improvement:** write the session-log entry in the same PR as the release; three releases went out without one.

---

## Session 13 — 2026-11-16 — Dev Plugin 0.7.6 review + Guardian 0.4.1

- Yagil asked for a review of Dev Plugin 0.7.6 (dev plugin PR #62). The user approved and merged it before the review started. Post-merge check: 39 suites · 4607 checks · 0 failures on Node 24, and our findings 1–4 are fixed (`docs/branch-policy.md` status). Item 5 is still open.
- Node 20 makes 4 `edit-approval` checks fail (already true in 0.7.5): the approval hook runs `node *.ts`, so on old Node every approved bug edit asks again. That's undocumented, and it's in the message to Yagil along with the missing server-side protection on the plugin repo's `main` (PR #62 merged with no CI or rule).
- Guardian 0.4.1 (PR #32, merged, CI green on macOS + Linux): routes verified against 0.7.6. 0.7.6 blocks every write without `jq`, so session start now adds a `TOOLS:` line and the opener shows one ⚠️ install line, only when the dev plugin is installed (item 3b for first-time users).
- Review agent: 5 findings in my first version, all fixed. The worst was a false claim that the QA plugin needs `jq`: its only hook matches `Bash` and fails open.
- Open: Yagil's reply (minimum Node version, server-side branch protection), live test §5e, deck update.
- **Process improvement:** before writing anything about another plugin's behavior into Guardian text, read that hook's matcher and its no-jq/error path. Grepping for `jq` isn't evidence (same lesson as Session 11: rules come from the owning plugin's code).
- **Next session:** Yagil's answers → if he confirms the minimum Node version, add a Node warning next to the jq one; then the deck update and live test §5e.

---

## Session 12 — 2026-11-16 — Protected branches + inspect-gate deadlock (0.4.0)

- Yagil's email (Dev Plugin 0.7.5 integration): investigated Guardian + dev plugin + inspector code, wrote `docs/branch-policy.md` (findings F1–F6, challenges, who-protects-what table). Key finding: the inspector on `main` gets its `Write` calls blocked but its `bun` writes land, so it leaves a half-written inspection. The block has to be at the command level.
- 0.4.0 (PR #30, merged, CI green macOS + Linux): gate shows ① `! git switch -c …` ② inspect and lets only that exact command through; new `hooks/write-guard.sh` (writes + Claude-started inspector on main/master/certain central); commit/push on a protected branch → deny; one definition `scripts/protected-branch.sh`; dev-plugin routes re-verified 0.7.5.
- User asked for challenge, not agreement, plus review by agents: 3 parallel reviewers (bypass / portability / integration) found 7 bypasses, the QA-plugin conflict and Claude starting the inspector. All fixed + tested (~500 checks); declined a per-project write-guard opt-out.
- Noam's bug (`edit-approval.ts` missing `mkdirSync`) is still in 0.7.5 → it's in the message to Yagil (org admin too), together with server-side branch protection, 3 small hook findings and the QA-exemption sign-off. The user sends it + the MD.
- Open: live test §5e (incl. whether `!` reaches the gate), QA owners' confirmation, deck update.
- **Process improvement:** in an integration change, run the "Claude calls it through a tool" path (Skill/Agent) and every other plugin's own git flow before writing the first version. The reviewers caught both, but they should have been in the design.
- **Next session:** Yagil's answers / live test §5e results → fix any ❌; then deck update (inspect gate, branch step, commit deny).

---

## Session 11 — 2026-11-09 → 11-16 — Live testing with the team: 0.2.4 → 0.3.7

- First tester + team bug reports drove 13 releases (PRs #17–#28, all merged after green CI): first-run tour not buried; only code goes into commits (plugin docs stay out, `commitPaths` per project); bundled `pre-pr` check before every PR; full `/plugin:command` names; `report-bug` skill + `bug-report.sh` (versions of every Ono plugin) — reports now arrive as files and get triaged here.
- ⛔ Inspect gate (0.3.0, user rule): un-inspected projects blocked on every prompt + slash command (`UserPromptSubmit` + `UserPromptExpansion`) unless the exact manager-approval sentence (today only); inspector outputs committed. Follow-ups: older-model inspection = done + refresh offer (inspector registry `knowledgeModel` carve-out), registry drift check in CI, nested project folders (`yestvos/YesTVOS`), Guardian finds an inspection on another branch.
- Guard hardening: every `git commit` / `git push` and every `PG_INCLUDE_FILES=1` needs the employee's permission prompt (Claude had committed on its own and used the flag itself). Suspect main branch (unusual `origin/HEAD`, >1000 ahead, `dev`) → ask once, save `.platform-guardian.json` for the team. Close-out never mid-plugin-step; resume knows dev-plugin 0.7.4 half-started plans.
- Plugin bugs triaged to Yagil, all fixed + version-bumped: maxBuffer `REPOSITORY_UNAVAILABLE` (0.7.1), deferred reproduction QA-handoff block (0.7.2), routing lost on interrupted `/analyze-bug` (0.7.4). Routes verified: dev 0.7.4, spec 0.6.1, inspector 0.11.1. Deck: 17-slide PDF/PPTX on the user's Desktop (pre-PR, report-a-bug, 3 example screens); employee guide `docs/employee-guide.md`.
- Yagil fixed the inspector report overnight (0.11.2: agent tools, Bun preflight, project root below the git root) → routes verified, Guardian 0.3.7. Open: coworker test of dev-plugin 0.7.4; deck not yet updated for the inspect gate + commit approval prompts.
- **Process improvement:** before shipping any new opener/hook behavior, read it as the employee (one question per message — the stacked-question bug came back in step 0b) and derive rules from the owning plugin's contract (registry / code), never from file names.
- **Next session:** user's new items → then deck update (inspect gate, commit approval) → field-check inspector 0.11.2 with the yestvos team (nested project).

---

## Session 10 — 2026-11-09 — Simulated live test, marketplace launch, onboarding, auto-updates, OnO rename

- Simulated the live test here (hooks/scripts on throwaway repos + model replies by agents): fetch cap drifted to ~7 s → watchdog timer; offline opener said "up to date"; ~15 opener/router/closer wording fixes. 0.1 → 0.2.3, PRs #3–#14 merged (user: no reviewer needed), CI green macOS + Linux.
- Repo public; Guardian in `ono-plugin-marketplace` 1.6.0 (#4). User changed the order: the tester installs from the marketplace like every employee (`docs/tester-guide.md`, checklist §0–§0b).
- Onboarding (user idea): first session → one-time emoji welcome + 5-step interactive tour (`skills/onboarding`); hook writes the marker. User-driven fixes: git check shows on the first message, never "hi" (example: "let's start"), every step says exactly what to type.
- Updates (verified in official docs): auto-update is off for org marketplaces and Claude Code updates only on a version bump → one-time setup in welcome/tour/guide, CI version-bump guard, daily drift check → one GitHub issue (`drift.yml`). Org Owners = Magen + Yagil → `docs/org-setup.md`.
- Repo renamed to `OnO-platform-guardian`; yes+ logo removed. Open: marketplace PR #5 (new URL — merge blocked without review; old URL redirects), live test, org setup.
- **Process improvement:** explain to the user in plain, non-technical words first (twice "I didn't understand") and verify any claim about Claude Code behavior in the docs before stating it — saved as memory `plain-language-first`.
- **Next session:** process the tester's filled `docs/live-test.md` → fix every ❌, bump version, merge.

---

## Session 9 — 2026-11-08 — Unblocking rollout: live-test setup, min version, visibility, MGA-83

- Autonomous (user: "close as many tasks as possible"). Org repos unchanged; drift guard clean; 264 checks green on macOS bash 3.2 + Debian; CI green on PR #3.
- G1.7 shortened: `scripts/live-test-setup.sh <app-repo-url>` builds the test repos + `pg/*` branches and fills the §0 table (versions, Ono plugins, hook time); 21 tests, mutation-checked.
- Min Claude Code **2.1.140** (verified in the raw CHANGELOG — the subagent's 2.1.153 was unsupported); in README, rollout, local marketplace branch (new commit `007c178`, not pushed). MGA-83 → Low: the four `figma` servers share one URL and Claude Code connects once (official MCP docs).
- Visibility **decided: public** — history audit clean (no secrets). Flip failed: `tomzion90` has only *write*; needs `OnOApps-Admin` (steps in `docs/rollout.md`).
- Still blocked on the user: admin flips visibility, live test, PR #3 reviewer (`magen`/`yagilcohen` need read access), org Owner.
- **Process improvement:** "since which version" questions → grep the raw CHANGELOG directly (one call), no subagent; check `permissions` via `gh api` before admin-level repo actions — none codified (one-off).
- **Next session:** process the filled `docs/live-test.md` → fix findings; once public + PR #3 merged: tag `platform-guardian--v0.1.0`, push the marketplace PR (G4.1, ask first).

---

## Session 8 — 2026-11-08 — G2.3 resume adapter, CI, Linux bug fix

- Autonomous session (user: "finish as much as possible"). Org repos re-fetched: no change since Session 6; `check-routes --strict` clean.
- G2.3 done: `scripts/resume-state.sh` — unfinished work + next step from all six plugins' own documents (formats traced by 3 parallel agents to plugin source → `docs/resume-state.md`); Matrix fingerprints byte-identical to `mqa.mjs` through every status. Injected at SessionStart; opener/router updated; live-test 5b. 71 tests, 38 mutants (survivors: dead code removed / one equivalent).
- CI: `.github/workflows/ci.yml` (macOS bash 3.2 + Linux, weekly drift check via new `scripts/fetch-org-plugins.sh`). Linux run (Debian container, git 2.47, mawk) caught a real Session-6 bug: bogus `"@{u}"` upstream on newer git — fixed. First real CI run: git ≥ 2.48 re-creates a deleted origin/HEAD on fetch → 3 test setups pinned (`followRemoteHEAD=never`); CI green on all three jobs.
- Caught my own hang: the Matrix config walk looped forever on a relative path (`dirname .` = `.`) — fixed + regression test; also one awk pass instead of ~10 processes per doc (<0.1 s on a real repo). First CI push failed on YAML (`: ` in a plain scalar) — fixed; now parsed locally before push.
- PR #3 updated (243 checks). Still blocked on the user: live test (G1.7), repo visibility, PR #3 reviewer, org Owner.
- **Process improvement:** parse workflow/YAML files locally (`python3 -c 'import yaml…'`) and run the suite on Linux (local `debian:stable-slim`) before pushing CI changes — none codified (one-off).
- **Next session:** process the filled `docs/live-test.md` (incl. 5b resume) → fix findings; or, once decided, G4.1 marketplace PR.

---

## Session 7 — 2026-11-08 — G3.5 commit guard, live-test kit, rollout prep

- Plan to the goal: ~3–5 build sessions left + 1–2 week pilot (≈4–5 weeks at 2–3 sessions/week); the critical path is external — test machine, PR #3 reviewer, org Owner, pilot team.
- G3.5 done: `hooks/pre-tool-use.sh` (PreToolUse on Bash) dry-runs `git add` / reads staged new files → `neverCommit` deny, stray working files ask, source silent. 53 tests, mutation-checked (survivors were dead code, removed); 155 total, plugin validates.
- G1.7 kit: `docs/live-test.md` (~30 checks incl. guard, latency, MGA-83 Figma prompts) for the user to run on the test machine and paste back.
- G4.1 prepared on local branch `add-platform-guardian` in the marketplace clone (1.6.0, README, CHANGELOG; validates; not pushed). G4.2 JSON + Owner steps in `docs/rollout.md`, verified against the official org-plugins doc.
- Open decisions (user): Guardian repo is PRIVATE while marketplace + 6 plugins are public — private breaks credential-less installs; PR #3 reviewer; org Owner; OK to push the marketplace PR after #3 merges.
- **Process improvement:** launch long test loops (mutation runs) with `run_in_background` from the start — none codified (one-off).
- **Next session:** process the filled `docs/live-test.md` → fix findings (+ G2.3 adapters if resume probes proved unreliable).

---

## Session 6 — 2026-11-08 — G1–G3 built, all six org plugins mapped, one consolidated PR

- G1 opener: `scripts/git-status.sh` (JSON vs. central branch, bounded fetch, NUL-safe, bash 3.2, no jq, fails open), `scripts/session-log.sh` (local notes, never in git), SessionStart hook, `session-opener` skill — fires on ANY first message, no trigger word.
- G2 router: 5 parallel agents mapped the org plugins (latest `main`) + matrix-studio → `routing/routes.json` (12 intents, human-only list — only Matrix enforces it itself, MGA-78), `work-router` skill, `scripts/check-routes.sh` drift guard (47 refs OK).
- G3 closer: real-token session-length hook (120k, +40k) with concrete how-to steps; `session-closer` skill (hygiene → commit → push → PR, never to central / never force); `committed-artifacts.json`; QA repos whose plugin hooks block Claude's git writes → commands handed to the employee.
- Decisions: specs → `docs/specs/<feature-slug>/`; all six org plugins bundled (QA team uses both QA plugins; router picks mobile/TV vs web from the task). README rewritten. MGA-78..83 logged.
- Shipped as one PR #3 (`platform-guardian-v0.1` → master); #1/#2 closed as superseded. 102 tests, mutation-checked; `claude plugin validate .` passes. Not yet live-tested.
- **Process improvement:** every user-facing text (hook messages, instructions) gets an exact-content + empty-stderr test — "it fired" isn't enough (the backtick bug slipped through). Memories added: one PR at end, close-out gives steps, Guardian independent of personal rituals.
- **Next session:** G1.7 live test on the test machine (hooks fire on startup + `/clear`, latency with a real remote, MGA-83 Figma prompts) → fix findings → G4.1 marketplace PR (ask first).

---

## Session 5 — 2026-11-08 — Ecosystem refresh, goal redefined, G0 done

- Re-cloned 6 OnOAppsDev repos (main = latest everywhere) and diffed vs July with 6 parallel agents: 22 baseline gaps closed/obsolete, 11 partial, 12 new (MGA-66..77) — `docs/ecosystem-status-2026-11.md`. The plugins now own phase gates, standards, QA readiness and CLAUDE.md, so the July MCP plan was archived to `archive/2026-07-mcp-plan/`.
- New goal (`docs/vision.md`): Guardian = the single plugin employees install and the coordinator into the org plugins — git-hygiene opener → intent routing → close-out with commit/PR and an explicit `/clear`.
- Git policy (user): central branch per project (usually `develop`, ask if unsure); never push to it without a PR; behind → ⚠️🚨 warn, employee decides. Guardian ships its own open/close (not the personal session-rituals): close = local session log (never in git) + plain summary + `/clear`; stray files Claude creates → `.gitignore` unless on the org plugins' committed-artifacts allowlist (G3.4/G3.5).
- Verified in official docs: plugin `dependencies` (bundle) + managed `enabledPlugins` make "install one plugin" native; mods expose context % but need Claude Code ≥ ~2.1.290 (local 2.1.280). Skeleton `.claude-plugin/plugin.json` 0.1.0 depends on the 4 core Ono plugins; validates.
- Open: Matrix plugins for everyone or Matrix projects only? Who is the claude.ai org Owner (G4)? Session 4 entry is missing from this log (backlog cites it for SC-2). Never install Guardian on this machine — local tests only.
- **Process improvement:** never fill identity fields from session context — codified in memory `no-personal-account.md`.
- **Next session:** G1 — `scripts/git-status.sh` + SessionStart hook + session-opener skill, tested against throwaway git repos (G1.1–G1.5 in `docs/backlog.md`).

---

## Session 3 — 2026-07-08 — Marketplace audit, architecture decisions, work plan finalized

- Cloned all 5 marketplace repos into `~/Projects/OnO Marketplace/`. Ran a two-pass agent workflow (5 parallel deep-readers + adversarial verifier) — found 47 gaps, 15 critical. Key finding: all iOS, Android, and React standards are empty placeholders on both main and the unmerged branch; 5 TV platforms have zero plugin coverage.
- Resolved SC-1 (org vs. project-level settings): three-layer model — Org (Repo B, universal standards) / Project (`.platform-guardian/`, Figma file IDs, cross-platform specs) / Platform (individual code repos). Feature specs do not go into Repo B.
- Defined two new Platform Guardian tools: `guardian_check_design_currency` (Phase 1 pre-development hard block if Figma/spec missing or stale) and `guardian_run_design_audit` (living design fidelity report per feature/sprint, living in `.platform-guardian/design-audit.md`).
- Updated `docs/backlog.md` (47 MGA gaps, M1.9, M2.7, Milestone 3.6 TV coverage) and `docs/gantt-gantpro.csv` (two parallel tracks, project end date 2026-10-12). Gap audit written to `docs/marketplace-gap-audit.md`.
- **Process improvement:** Added "scan → workflow" rule to memory: any session involving a multi-repo or multi-file scan must propose a workflow before any solo reads begin. Fire this check at Step 4 of the opening ritual, before focus options are presented.
- **Next session:** SC-2 (auto-review agent decision) + Trello board setup (Make integration or manual) → then M0.1 git init to open the implementation track.

---

## Session 2 — 2026-07-08 — Work plan, backlog, and Gantt

- Created `docs/backlog.md`: ~35+ sessions across 7 milestones — Standing Checks, Foundation, MCP Server MVP (8 items), Audit Engine (6), CLI+DX (3), Marketplace Gap Audit (3, pending access), Org Knowledge (6+), Integration & Pilot (5).
- Added Milestone 3.5 (Marketplace Gap Audit) after user confirmed they will grant marketplace repo access; M4 scope is marked TBD pending audit findings — empty plugins will be sized and assigned after MGA-3.
- Created `docs/gantt.html`: 12-week standalone HTML Gantt with two parallel tracks (Technical + Marketplace/Content), today marker on W1, pending-access stripes for unscoped items.
- Added English-only language rule to `~/.claude/CLAUDE.md` — was empty; rule was missing and caused mid-session correction when I mirrored user's Hebrew.
- **Process improvement:** At session open Step 2–3, if `~/.claude/CLAUDE.md` is empty, prompt user for standing org-level communication rules before proceeding.
- **Next session:** Grant marketplace repo access → run gap audit (MGA-1/2/3) → refine M4 scope and session count → update Gantt with findings.

---

## Session 1 — 2026-07-07

**Focus:** System design and documentation — session 0 (no prior state)

- Defined full system architecture: Platform Guardian plugin (Repo A) + Company Marketplace as org knowledge source. Plugin is MCP server installed per developer; Marketplace is queried automatically at every session start.
- Specified 7 sequential workflow phases with explicit gate conditions, human approval gates (Phase 4 requires PM + Tech Lead), and an emergency bypass protocol for production incidents only.
- Defined 13 knowledge domains required in the Marketplace: Design System, Product Spec, Architecture, Dev Guidelines, AI Rules, Platform Constraints, QA, Release/CI-CD, Security, Performance Budgets, Localization, Monitoring, API Contracts.
- Resolved all governance decisions: Repo A — owner + 1 reviewer per PR; Marketplace — domain owner approves publish + 1 reviewer; Marketplace versioning — semantic with tiered developer response (Major blocks, Minor warns + re-check, Patch notifies).
- Delivered interactive HTML (`docs/process-overview.html`) with 7 tabs: Overview, Workflow Phases, Knowledge Domains, Platforms, Rules Engine, Repo Structure, Governance, How It Works.

**Additional context (end of session):**
- User is on Claude for Organizations. Org-level settings should be defined for the entire org — not just per-project. Critical rules (no bypass of security gates, no direct commit to main, mandatory Platform Guardian onboarding before feature work) belong in the org-level system prompt so no individual developer can override them. These are separate from project-level CLAUDE.md. Define: what is org-absolute (cannot be overridden by any CLAUDE.md or developer instruction) vs. what is project-configurable. This needs a dedicated session.
- User requested a persistent auto-review agent that checks every response before delivery. Honest assessment: Claude Code has no mechanism for a true independent agent to intercept responses in real-time. What IS buildable: (1) a UserPromptSubmit hook that injects a self-review instruction before every prompt, (2) a commitment to invoke peak-quality or spawn an adversarial Agent for all significant architectural decisions, (3) a global CLAUDE.md rule enforcing this. This is the practical maximum. A truly independent reviewer requires a separate Claude invocation per response — expensive but possible via hooks. Decide in next session whether the value justifies the cost.

**Process improvement:** Run opening ritual at session start — confirm language (English) before any work. Don't wait for user to correct mid-session.

**Next session:** Work plan + timeline + backlog. Also: (1) define org-level vs. project-level Claude settings, (2) decide auto-review agent approach and implement it. Pilot platform recommendation: iOS Mobile.

---
