# Changelog

## [0.9.3] — 2026-12-15

**Approvals no longer ask you to leave auto mode.**

- Since 0.9.0, when Claude recorded a dev-plugin decision (plan approval, code-edit approval or expand, replan / close / other lifecycle decision, QA handoff approval, lock recovery) in **auto** mode, Guardian blocked it and told the employee to switch to the normal mode (Shift+Tab) or run the command with `!` — at every decision, several times per bug (reported by Raz and others, 2026-12-15). That rested on a wrong assumption: Claude Code's hooks docs ("PreToolUse `ask` decisions in auto mode") say a hook's `"ask"` in auto mode goes to the permission prompt and the classifier doesn't decide it.
- Now auto mode gets the same confirmation prompt as the normal mode: one click, no mode switch. The protection is unchanged — the employee's own click is still the proof, and Claude can't answer the prompt.
- Still refused where no prompt can show: `bypassPermissions`, `dontAsk` and unknown modes. The message there now says "switch to normal or auto mode".
- The router no longer tells Claude to ask for a mode switch in auto mode.
- Tests: `pre-tool-use.test.sh` 299 → 306 — auto mode asks for plan approval, code-edit expand, lifecycle apply, QA handoff, lock recovery and an unreadable call (with its warning), with no "switch" text; bypass still denies and names normal or auto mode. Mutation-checked both ways (auto back to deny; bypass let through). `dev-plugin-integration.sh` on Dev Plugin 0.9.5: 14/14 (auto → ask, bypass → deny).
- Independent review before merge (2026-12-15): nothing blocking. Noted as an existing limit, not new here: something set up to answer prompts for the employee (an unmanaged mod, another plugin's PermissionRequest hook) answers this one too, in every mode (`docs/dev-095-integration.md` § 7a).

## [0.9.2] — 2026-12-09

**The approval prompt's "Exactly:" line works with the dev plugin's own call form.**

- 0.9.1 showed values only for a "plain" call and treated any `$` as unreadable — but the dev plugin's commands write every decision helper as `node --no-warnings "${CLAUDE_PLUGIN_ROOT}/scripts/<helper>.ts" …`. When that reaches the Bash command unexpanded, 0.9.1 showed the "couldn't read this call exactly" warning instead of the values on every real call (safe, but the new line never appeared). Found right after the 0.9.1 release, by checking the plugin's command files rather than hand-written test calls.
- `scripts/helper-call.awk` now reads `${CLAUDE_PLUGIN_ROOT}` / `$CLAUDE_PLUGIN_ROOT` as part of the script path: it only says where the script lives; the words the helper gets don't depend on it. Any other `$` still means no values.
- Tests: `pre-tool-use.test.sh` 290 → 299 — every decision helper in the exact form the dev plugin 0.9.5 commands use, the unbraced form, a longer variable name, and the plugin root next to another variable.

## [0.9.1] — 2026-12-09

**Verified against Dev Plugin 0.9.5** (PR #70, merged as `2d0f309` = final RC `d2af711`), plus three changes from Yagil's and Boris's reviews.

- `routes.json` `verifiedAgainst` → `ono-mobile-dev-plugin` 0.9.5. check-routes `--strict`: 0 errors, 0 drift. `tests/dev-plugin-integration.sh` on the merge commit: 13/13. Since the RC Guardian 0.9.0 was built against (`0006862`) only version stamps and one readiness-contract line changed.
- **A slow commit check no longer lets the commit through.** Before, if the dev plugin's staged check outran Claude Code's 30 s hook limit, Claude Code ran the commit unchecked. Now the check has its own deadline (50 s from the hook's start, `PG_COMMIT_CHECK_BUDGET`; the hook's limit is 60 s): out of time → the commit is denied, Claude tells the employee and retries once, the plugin's processes are stopped — TERM, then KILL a second later for anything that ignores it, found through `ps` where there is no `pgrep` (Git Bash). The hook measures from its own start (an inherited `SECONDS` doesn't count), and a budget above 50 s, not a number or with a leading zero is read safely (≤ 50), so the answer's parse still fits in the hook's 60 s. (Yagil, 0.9.5 review.)
- **The approval prompt names exactly what is decided.** Besides operation, bug, `--by` and `--reason`, the prompt now has an "Exactly:" line: the transition and `--to` / `--files` / `--file` / `--boundary` / `--trigger` (`bug-transition.ts apply`), the plan path (`work-approval.ts approve`), the task / file (`edit-approval.ts`), the accepted Major findings (`qa-handoff-gate.ts`); the `--expect` / `--fingerprint` token is shown on its own line, for the record (the plugin never shows it to the employee, so there's nothing to compare). New `scripts/helper-call.awk` reads the call the way each helper reads its own arguments (0.9.5 source: positionals and flags, `--flag=value` only where the helper accepts it, first or last repeated flag as the helper does) and only from the simple command that holds it: words in `--reason` or in another command never reach the prompt, quoted paths with spaces stay whole, and a supersede names the superseded bug, not `--to`. Values are shown only for a plain call: anything that makes bash hand the helper other words than the text shows — `$`, backticks or a function anywhere in the command, `{ }` / `[ ]` / `*` / `?` expansion, a word starting with `~` or `#`, a redirection in the helper's command, unclosed quotes, a helper name that isn't a word of its own (inside `bash -c '…'`, `eval`, a here-doc, even `--reason` text) — shows no values and a "couldn't read this call exactly — read the command below" warning. A control character in the command (CR, form feed, backspace — bash passes them, Guardian's JSON reader drops or rewrites them) or a newline inside a value also means no values. Calls with a flag before the subcommand (`bug-transition.ts --root . apply …`), `a''pply` or `ap\`+newline`ply` were not asked before; now they are. A helper whose subcommand Guardian can't see — `$'apply'`, `${x:-apply}`, `"$@"` in a function, `xargs`, a glob or `$( )` in the script name — is now treated as a decision: asked with the warning, denied in modes without a prompt (before: no prompt at all, so in bypass mode it ran without a click). (Yagil, 0.9.5 review.)
- **One decision per command.** Two state-changing helper calls in one Bash command (`approve … && approve …`, also one hidden in `bash -c '…'` or after a here-doc — counted in the raw text too) are now refused: one click would have answered both, while the prompt described only the first. Read-only calls next to a decision (`verify && approve`) are fine.
- **Questions raised in the chat aren't lost on `/clear`.** The closer lists open questions that came up only in the conversation and offers to save them: into the feature's existing questions file if the team keeps one, otherwise into the session log's new **Open questions** line — never into a Feature Analysis, Design Doc or plan (an edit can void an approval). The opener mentions them next session. The full open-questions flow (a file per feature, "needed before" gates in `/dev-design-start`) is a dev-plugin proposal (Boris, 2026-12-09) sent to Yagil for 0.9.6; Guardian reads it once its format exists.
- Kept as known limits (`docs/dev-095-integration.md` § 7a): helper calls built from variables / globs / `xargs`; two parallel Bash calls changing the index between check and commit.
- Three independent reviews before merge (2026-12-09). The third found control characters reaching the helper unseen and decisions with an unreadable subcommand getting no prompt at all (also in 0.9.0) — fixed and tested. The second found the prompt still trusting redirections, brace expansion, `#` comments, functions and calls hidden in strings, `edit-approval`'s `--flag=value`, and a watchdog that sent TERM only — all fixed and tested. The first found the first "Exactly:" draft reading values from `--reason` text and other commands, cutting quoted paths, naming the `--to` bug for a supersede, missing two decisions in one command, and the deadline leaving processes behind without `pgrep` — all fixed and tested.
- Tests: `pre-tool-use.test.sh` 226 → 290 (all three reviews' reproductions, each review case above, repeated flags first / last as each helper reads them, `--flag=` where a helper ignores it, variables / `$( )` / wrapped calls, two decisions in one command and in auto mode; deadline: deny in time, plugin processes stopped with and without `pgrep`, fast answer doesn't wait for the watchdog, inherited `SECONDS`, bad budget value). Each new branch mutation-checked except the 50 s cap (needs a 50 s wait).

## [0.9.0] — 2026-12-08

**Ready for Dev Plugin 0.9.5 (Bug Flow stabilization).** Guardian now enforces its side of the dev plugin's 0.9.5 integration contract (`docs/guardian-integration.md` § 11 in PR #70), checked against the real 0.9.5 code (`0006862`) and the current 0.9.4. With 0.9.4 nothing new fires except the approval prompt — no lifecycle records exist yet.

- **Closed bugs are never offered as a continuation.** `resume-state.sh` reads the bug's lifecycle record (`docs/bugs/<key>/bug-disposition.json`): a cancelled, abandoned or superseded bug is no longer listed at session start (before: "next: `/implement-task bug:X T2`" for a bug the developer had cancelled). A record that vanished (the plan's `lifecycle_record` marker or HEAD says it existed) or can't be read is listed as a stop, never as work to continue. A reactivated bug is listed as before.
- **The commit can't carry a closed bug's changes.** In a repo with lifecycle records, the commit guard asks the dev plugin `pr-readiness.ts --boundary staged` before every `git commit` Claude runs and refuses on its blockers (`CLOSED_WORK_STAGED`, `BUG_DISPOSITION_*`, …), showing the plugin's own lines. Fails closed (within the hook — if Claude Code's 30 s hook timeout ever fires, it treats that as a non-blocking error and the commit goes to the normal permission prompt): an older dev plugin — 0.9.4 silently ignores `--boundary` and answers the PR question, so a reply without `boundary: "staged"` is never read as "ready" — no Node.js, no answer, an unreadable answer or an unknown blocker all stop the commit with what to do. A commit that stages files itself (`git add … && git commit`, `-a`, paths, a git alias that does) is refused there: stage first, then commit alone. A commit Guardian can't place (`bash -c`, `cd $VAR`, `pushd`, `GIT_DIR`, `--git-dir`) is refused when the session's repo has lifecycle records. `/usr/bin/git` and git aliases (`git ci`, `-c alias.x=commit`) are read as what they run; redirects and here-doc messages are not paths. Repos without lifecycle records never run the check (no delay). The closer now stages and commits in two commands. The Bash hook timeout is 30 s (was 10) for the check.
- **The lifecycle records go into the commit.** `bug-disposition.json`, `approvals/**` and `unapproved/**` under `docs/bugs/<key>/` are on `requiredInPr` (before, the commit guard held them back as "not code" — every bug with an approved 0.9.5 plan writes `approvals/`, and the PR check then blocks without them).
- **Decisions need the employee's click.** A state-changing helper — `bug-transition.ts apply`, `work-approval.ts approve`, `edit-approval.ts approve | expand`, `qa-handoff-gate.ts approve`, `lifecycle-lock.ts recover` — gets a permission prompt naming the operation, the bug, `--by` and `--reason` ("approve only if YOU just chose this exact option"). The subcommand is read as the first argument after the script, case-insensitively, across `\` line breaks, `;`, `|`, `>` and quotes. Not readable, and documented as such: the script name in a variable, a glob, or `xargs`. In `auto`, `bypassPermissions`, `dontAsk` or an unknown mode (hook input `permission_mode`) Claude Code shows no prompt, so Guardian refuses the call and tells the employee to switch mode or run it with `!`. Read-only calls (`verify`, `preview`, `status`, `analyze-bug.ts start`) and stop operations (`task-state … failed | blocked`, `abandon`, `edit-approval revoke`) are never asked.
- **Only the plugin's helpers write the records.** The write guard blocks Write / Edit on `bug-disposition.json`, `approvals/`, `unapproved/` and `.git/ono-locks/` on every branch, and any edit that adds, changes or removes a Bug Work Plan's `status`, `approved_*`, `lifecycle_record`, `**Replan decided by:**` or `**History integrity:**` line — judged by applying the edit to the file (also mid-line edits and `replace_all`), ignoring case and `..` in the path (a new plan with `status: draft` and body edits go through). The commit guard blocks removing or rewriting them through Bash (`rm`, `mv`, `cp`, `sed -i`, `>`, `tee`, `find -delete`), shell edits of a plan (`sed -i`, `>` — use the Edit tool), and deleting a bug folder in a repo with lifecycle records; `git restore` of a record is allowed. Not covered: writes by other programs (an IDE, a script) and `git checkout <older commit> -- <record>` — the plugin's hash chain detects a rolled-back record.
- **Routing:** `routes.json` `humanOnly.approvalEdits` covers every 0.9.5 decision helper (fingerprint, `--expect` token, name and reason from the employee's own answer; "Continue", a bare "yes", an earlier approval or a recovery hint is never one); new `humanOnly.devOutcomes` lists how each 0.9.5 outcome is handled — any outcome not listed is a stop.
- **Unchanged:** Guardian reads no `PRE_PR_READY.python` / `regenerate` field and validates no checkpoint payload, so the interpreter object (DEV-24) and `summary` / `accessibility.noMechanicalCheck` (DEV-23 / DEV-29) need nothing here; Guardian adds no Python or browser probe of its own. check-routes `--strict` against the 0.9.5 RC: 0 errors, 0 drift (the RC still says 0.9.4 — `verifiedAgainst` moves to 0.9.5 after its release).
- Independent review before merge (2026-12-08): found the helper prompt missing `;` / `|` / quoted / line-broken / upper-case calls, mid-line plan edits, `..` / case path spellings, bug-folder deletion, redirects and here-doc messages read as paths, and `/usr/bin/git` / aliases / `cd $VAR` / `GIT_DIR` commits — all fixed and tested. Known limit: two parallel Bash calls can change the index between the check and the commit.
- Tests: `pre-tool-use.test.sh` +86 (helpers × modes, stop operations, record removal, commit boundary with a fake plugin: ready, staged blocker, 0.9.4 answer, unknown blocker, no flag, garbage, silence, not installed, self-staging forms, wrapped commit, marker-only repo, protected branch first), `write-guard.test.sh` +30, `resume-state.test.sh` +12 (also run on CRLF copies). Scenarios also run against the real dev plugin 0.9.5 and 0.9.4 code on a repo whose bug was closed by `bug-transition.ts` (`docs/dev-095-integration.md`).

## [0.8.5] — 2026-12-02

**Verified against Dev Plugin 0.9.4.**

- `routes.json` verified against `ono-mobile-dev-plugin` 0.9.4 (PR #69, merged as `e2c07a9`, identical to the independently reviewed `aa195c8`): no command, skill, agent, hook registration, `feature-flow.ts` / `work-approval.ts` / `pr-readiness.ts` output or document format that Guardian reads changed — only version stamps. check-routes `--strict`: 0 errors, 0 drift.
- What 0.9.4 fixes for employees: the `.env`-anywhere-in-the-path false block from 0.9.3 (DEV-12, e.g. `src/environments/app.environment.ts`), consistent Unicode file-name handling in the code-edit approval prompt (DEV-17), and full-history regression checks in its CI (DEV-18).
- Not in 0.9.4 (Yagil, separate releases): the platform question after routine `build.gradle` / `.gitignore` / `.platform-guardian.json` changes (Guy's yestv_aos run), and DEV-16 chat approval in the feature flow (0.9.5, contract being agreed with Guardian first).

## [0.8.4] — 2026-12-02

**An older branch or commit of an inspected project is no longer blocked.** Looking at or testing old code needs no inspection and no manager approval.

- **Bug report (2026-11-30, Alex, `yes_plus_mobile_android`):** to check whether a player bug (black screen on rotate) already existed in an older version, the developer checked out a commit from Oct 26 (detached, 85 behind `develop`). `develop` already has the project inspection, but that commit predates it, so the inspect gate blocked every message, including "report a bug". The only way on was the manager-approval sentence, typed with no manager involved.
- **Now:** `on-central` (the central branch has the inspection, this branch or commit doesn't) is not gated. Session start tells Claude, and the opener shows one ℹ️ line: the project knowledge isn't in this checkout, fine for looking and testing; to change code you want to keep, work on a branch that's up to date with the central branch. No question, no merge or switch on Claude's own.
- **Unchanged:** a project that was never inspected, or whose inspection isn't finished, is still blocked until `/ono-project-inspector:inspect` or the manager-approval sentence; the inspector still never runs on a protected branch; edits on `main` / `master` and commits / pushes on protected branches are still blocked.
- **Detached HEAD behind the central branch:** the opener shows one ℹ️ line ("an older commit — fine for looking and testing; to change code I'll create a branch from the up-to-date `develop`") instead of the ⚠️🚨 "behind" alarm with merge / rebase options, which made no sense on a commit checked out on purpose.
- **"Older" is checked, not assumed:** `on-central` now needs the central branch's inspection to be complete (all stage files, not just `AUDIT.md` + `overview.md`) and this checkout not to contain the commit that added `AUDIT.md` there. A branch made after the inspection that deleted or moved the files is `missing` and stays blocked (merging it would delete the team's inspection).
- **Trade-off, chosen knowingly:** a long-lived feature branch forked before the inspection now works without the project knowledge, with only the ℹ️ line (before, the banner forced a merge). Its PR brings it up to date anyway, and the opener still shows the ⚠️🚨 "behind" warning for a branch.
- The gate's `git merge <central ref>` exception is gone with the block it existed for.
- Tests: `inspect-gate.test.sh` +12 (on-central: messages, "report a bug", Ono commands and the inspector on the old work branch allowed; detached old commit allowed, no override recorded; inspector still blocked on the central branch and on an old `master`; a branch that deleted the inspection → missing + blocked; a partial central inspection → not on-central). Both new guards mutation-checked. Independent review before merge.
- Docs: DEV-16 (feature-flow chat approval) moved to dev plugin 0.9.5. Dev plugin 0.9.4 (PR #69) changes nothing Guardian reads (check-routes 0 errors at `aa195c8`).

## [0.8.3] — 2026-11-29

**On the central branch (`develop`), file edits get a one-time warning instead of a block.** `main` / `master` stay blocked.

- **Bug report (2026-11-29, `yes_plus_mobile_android`):** debugging a bug on `develop` (add debug logs, run the app, try a fix, remove the logs, nothing to commit), every edit Claude made was blocked. The developer switched to another branch so Claude could edit, then back to `develop` to run the app, five times in an hour. The uncommitted changes moved with each switch, so the block protected nothing and only added friction.
- **Now:** on the project's central branch the edit goes through. The first edit in a session (per repo) shows the employee one line ("fine for a local test; commits and pushes here are blocked; move to a work branch to keep the change") and tells Claude the same, so it does what was asked and offers a work branch when the change should be kept. No permission decision is returned, so the normal permission flow is unchanged.
- **Unchanged:** file edits on `main` / `master` are blocked (also when the central branch is `master`); commits and pushes on every protected branch are denied; Claude never starts the Project Inspector on a protected branch; the router still starts planned flows (bug, feature, QA, inspection) on a work branch. `docs/branch-policy.md` has the reasoning.
- **Commit guard hardened with it:** a commit or push inside a command Guardian can't fully read (`bash -c`, `sh -c`, `eval`) used to get a permission prompt; on a protected branch it is now denied, so the edits allowed on `develop` can't reach it through a click.
- Tests: `write-guard.test.sh` (+11: warning on `develop` with its wording, once per session, again in a new session, another repo, no session id, old markers cleaned up, git-ignored file, central `master` still blocked, Inspector still blocked on `develop`; the 2 MB speed test now really sends 2 MB), `pre-tool-use.test.sh` (+4: wrapped commit / push on `develop` denied, on a work branch still asked). `docs/live-test.md` 5e.7 updated.

## [0.8.2] — 2026-11-29

**Verified against Dev Plugin 0.9.3; the bug flow's own approval is no longer read as forbidden.**

- **`routes.json` verified against `ono-mobile-dev-plugin` 0.9.3** (independent review of PR #68 at `a25dd9a`): no command, skill, agent, hook registration or document format that Guardian reads changed (the contracts only moved their version strings). check-routes: 0 errors.
- **The bug flow's approval goes through.** Guardian's rule "never flip a planning document's status, even when the employee asks" could be read as forbidding `/analyze-bug`'s own step 9 ("Approve — as: ‹name›" → `work-approval.ts approve`, which records who approved and binds it to the plan's content). The router and `routes.json` now name it as the one exception: on the employee's explicit answer, run the helper the command names; never write `status` / `approved_*` by hand. Feature-flow documents are unchanged (manual edit) until the dev plugin extends this approval to them (DEV-16, planned for 0.9.4; moved to 0.9.5).

## [0.8.1] — 2026-11-26

**Bug reports show the plugin versions that are really installed.**

- **A plugin installed more than once was reported with the wrong version.** Claude Code records an install for the user and, separately, for a project folder (project / local scope). `bug-report.sh env` printed only the first entry, so a report from yestv_aos (Raz, 2026-11-26) said Guardian 0.5.1 and dev plugin 0.7.7 while the session ran 0.7.2 and 0.8.0. Now every entry gets its own line with its scope, a project entry says whether it is this repo's (also from a subfolder, a relative folder or a symlinked path), `· running` marks the copy the report runs from, and `· files <version>` shows when the cache folder holds another version than the list records. Windows paths (`C:\\…` in the list, `/c/…` in Git Bash, any case) compare equal, and a `{` or `,` in a folder name no longer drops the plugin from the list.
- Tests: `bug-report.test.sh` (+12: user + project + local entries in Claude Code's pretty-printed format, this repo vs. another folder, subfolder through a symlinked path, relative folder, running copy, cache folder mismatch, Windows backslash paths, braces and commas in folder names; mutation-checked). Independent review before merge.

## [0.8.0] — 2026-11-26

**Developer and QA environments are independent: the developer setup is Guardian + Inspector + dev plugin** (Yagil's request, a permanent arrangement and not only for Sunday's workshop). The QA plugin is the QA team's.

- **`ono-plugin-qa` is no longer a Guardian dependency** (`.claude-plugin/plugin.json`), so new installs don't get it. The QA team installs it themselves (`docs/org-setup.md`). Removing a dependency doesn't uninstall it, so on a computer that still has it, the opener says once that developers can remove it and the QA team keeps it (new `QA PLUGIN` line; never at the same time as the first-time welcome).
- **A "…qa…" folder no longer blocks a developer's commits.** Guardian's report used to set `guards.onoQaCommitBlocked` for any repo whose folder name contains "qa", whether or not the QA plugin was installed, and the closer then handed the developer git commands instead of committing. Now this only applies while `ono-plugin-qa` is installed and not turned off (unknown plugin list → assumed installed, as for Matrix QA). New `ono-plugin.sh active <plugin>`.
- **The write guard's QA exemptions follow the QA plugins.** On a protected branch, the guard let writes through in a "…qa…" repo that has sibling repos (ono-plugin-qa's auto-detect) and in `qa/` next to `matrix-qa.config.json`, even with no QA plugin installed. A developer's own "…qa…" repo on `main` was not protected. These exemptions now apply only while that plugin is installed and on.
- **Write guard: Windows native paths.** Claude Code on Windows sends `C:\repo\a.ts` (also `C:/…`, `\\?\C:\…`). The guard read them as relative and joined them onto the session folder, so with the session outside the repo a write on a protected branch went through. Dev plugin 0.9.2 fixed the same bug in its own guard (independent review of PR #67). They're now converted to Git Bash's `/c/repo/a.ts` first; only when such a path is present, so other writes start no extra process. Upper / lower case was already handled: the guard asks git about the folder, and git resolves it whatever the case.
- **0.7.5's line-ending fix skips `ono-plugin-qa`.** On Windows it's a leftover of Guardian < 0.8.0 on a developer's computer (the QA team works on Macs). Switching its guard on there could block that developer's commits through the same folder-name rule. Yagil also flagged that rule, and its `jq` use without a Node fallback, in his source review.
- **Router:** for a QA intent without the QA plugin, it says that's the QA team's plugin, and that a developer hands work to QA with the dev plugin's `/create-dev-qa-notes`. Onboarding no longer mentions a web QA plugin (dropped in 0.5.0).
- **Unchanged, and checked for this release** (Yagil's list):
  - routing of developer intents uses only dev plugin and inspector commands (`routing/routes.json`);
  - the closer's PR path needs only the dev plugin's `ono-pr-readiness` contract (`scripts/dev-plugin.sh`, `skills/session-closer`), and Guardian runs no pre-PR or review of its own (its pre-PR skill was removed in 0.7.0);
  - no hook or PR script refers to the QA plugin;
  - QA-sourced bugs, handoffs and results are still read from the documents (`scripts/resume-state.sh`, `docs/resume-state.md`) without the plugin.
- **`routes.json` re-verified against dev plugin 0.9.2** (routing freshness, environment words, step-5 correction, Windows main-branch paths, Inspector 0.14.0 hashes). No command, document or PR-readiness change Guardian depends on.
- Docs: README (routing table, git rules, install), org setup, rollout, tester guide, vision (the decision).
- Independent review: the owner's six questions all YES (with file:line evidence), no must-fix. Two should-fixes, both fixed: `ono-plugin.sh active` no longer counts a QA plugin installed only for another project; the Windows path conversion is plain bash (no process; on Windows the session folder is always `C:\…`, so it runs on every write). Also fixed: `git-status.sh` honours `CLAUDE_CONFIG_DIR` for the plugin list. Left as is: UNC paths (`\\server\share`) aren't converted, as before.
- Tests: `git-status.test.sh` (+3: QA plugin installed / not installed / turned off / unknown list), `write-guard.test.sh` (+12: QA plugin only for another project; QA exemptions with and without the QA plugins; Windows `C:\`, `c:/`, `\\?\`, notebook, relative-from-Windows-session, work branch, outside any repo), `session-log.test.sh` (+6: the one-time QA PLUGIN line), `hook-eol.test.sh` (QA plugin never touched; read-only case moved to the dev plugin).

## [0.7.6] — 2026-11-25

**The project-docs freshness check asks the inspector itself (Inspector 0.14.0 `freshness --ref`)** — backlog A4, done now that the inspector measures one exact commit and reads CRLF correctly.

- **`inspect-status.sh drift` runs the inspector's `freshness "<project>" --ref <central commit>`** when an inspector with Node.js (0.12.0+) is installed for this project. Its rules decide which files are source and which are build manifests, and it knows missing knowledge-model sections. Guardian no longer depends on its own copy of those lists. Guardian keeps what the contract leaves to it: the central branch, the thresholds (30 files / 30 days, or a signal), the once-a-day pacing and the "refresh branch already on the remote" check.
  - **Checked on every call, as the contract asks:** `contractVersion` 1, `ref.requested` equals the commit Guardian passed (the resolved central commit, so a branch / tag name clash can't matter), and `ref.resolved` equals `checkedHead`. A `REFRESH_RECOMMENDED` must carry all four analysis counts. Anything else is treated as unknown, and Guardian falls back to its git-only check. That covers Inspector 0.13.0, which ignores `--ref` silently.
  - **Fallback to the git-only check:** an older inspector, no inspector, a Node.js the plugins don't support (the session-start TOOLS line; `PG_FRESHNESS=off`), less than 1.5 s left in the start-up budget, a crash, a run past its time limit or output that isn't the contract. The git-only check is unchanged.
  - **Session start stays inside Claude Code's 20 s:** the inspector gets what's left of the 12 s budget minus 3 s for the fallback, at most 6 s (`PG_FRESHNESS_TIMEOUT`). The check now runs **once a day per repo whatever the answer**. Before, only a `stale` answer was remembered, so `current` / `behind` re-ran every session. The inspector is run with the Node.js binary already running (`process.execPath`), not by name, so a Windows `.cmd` shim (fnm, volta) can't break it. Its path is derived without `dirname`, so a Windows `C:\…` install path is kept.
  - **What maps to what:** `COMPLETE` → current; `BASELINE_UNKNOWN` / `NOT_APPLICABLE` → unknown (never offered); `REFRESH_RECOMMENDED` → stale when a build manifest changed, a top-level folder was added or removed, a knowledge section is missing, or the thresholds are met, otherwise behind. Changed platform files (`surface-evidence-changed`) are named next to another reason but never trigger the offer on their own: a platform's evidence can be a whole app folder, and the offer would come back every day.
  - **Run against the real Inspector 0.14.0** on its own inspected 0.11.3 fixture (Node 24): `COMPLETE` on the inspected commit; after a `package.json` change, a new folder and a CRLF change in `tizen/config.xml` → stale with the same reasons as the git-only check. The inspector path takes about 1.6 s on macOS, against 0.6 s for git-only, once a day per repo. **Not yet seen on Windows:** a failure there falls back to the git-only check silently, so the `source=inspector` mark in the INSPECT DOCS line is what to look for.
- **Opener:** with `source=inspector` the INSPECT DOCS line gives counts ("2 build files", "a missing knowledge section") and the affected platform ids.
- **`routes.json` re-verified against dev plugin 0.9.1** (Windows hook line endings only; no command or document change) **and Inspector 0.14.0** (CRLF parsing, canonical hashes, `freshness --ref`, recovery doc; no command change, `AUDIT.md` table unchanged). With dev plugin 0.9.1 installed, 0.7.5's line-ending fix finds nothing to do for it. It stays for ono-plugin-qa and older installs.
- `tests/inspect-gate.test.sh`: 26 new checks with a fake inspector and fake Node — every status, the platform-files-alone rule, the model gap, the threshold, and every fallback (ref not echoed, wrong `requested`, `resolved` ≠ `checkedHead`, contract version 2, unknown status, no signals, not JSON, crash, hang cut at the timeout, off switch, inspector without Node, no inspector). The earlier git-only drift checks run with `PG_FRESHNESS=off`. Session-start wiring: a supported Node uses the inspector, an unsupported one or a nearly spent budget uses git-only, and the second session of the day doesn't run the check again. Eight mutations caught.
- Independent review: 2 must-fix (the time budget could be overrun → the inspector gets only what's left; "once a day" was only true for `stale` → now for every answer) and 3 should-fix (`process.execPath`, no `dirname` on a Windows path, session-start wiring untested), plus the `checkedHead` = passed commit check and no empty platform list. All fixed. Known: a killed inspector's own child `git` may finish on its own.

## [0.7.5] — 2026-11-25

**Other Ono plugins installed with Windows line endings: Guardian fixes them at session start, so their guards run** (Ekaterina's count on a real Windows machine, Session 22).

- **What was wrong.** Ekaterina's installed ono-mobile-dev-plugin 0.9.0 and ono-plugin-qa 0.11.0 had CRLF on every line of every hook script. It's the same `bash\r` shebang Guardian had until 0.7.4: Claude Code can't start the hook (`env: bash\r: No such file or directory`, exit 127) and treats that as a non-blocking error. On that computer the dev plugin's main-branch guard, secrets scan, approval-before-code prompt and `/review-pr` read-only guard, and the QA plugin's git-write guard, blocked nothing. A comment in scan-for-secrets.sh (lines 9–11) says it too: any non-zero exit other than 2 is a non-blocking error that lets the write through.
- **New `scripts/hook-eol.sh check|fix`.** For every ono-plugin-marketplace install except Guardian, and only inside Claude Code's plugin cache (`…/plugins/cache/…`; a marketplace added from a local folder is someone's working copy), it looks at `hooks/*.sh`, `hooks/*/*.sh` and `scripts/*.sh` (never `*.test.sh`, never a symlink). It finds the ones with any CR (counted with `tr`, since Git Bash's `grep` can't see CR; a CRLF body behind an LF shebang breaks bash too) and removes the CRs. The fixed file replaces the old one by rename: atomic, so two sessions starting at once, a hook running right now or a kill halfway never leave a half-written script. The executable bit is kept. Partly fixed → one `fixed` and one `failed` line, each naming only its own files. On `autocrlf=true` clones of the real plugins, the fixed files are byte-for-byte the plugins' committed files, and the hook goes from exit 127 to running.
- **The session-start hook runs it before anything else can use the hooks** and says it once: a `HOOK FIX:` line, which the opener turns into one ℹ️ line naming the plugin and its guards in plain words. It's also item 3e of the first-time welcome. No write access → `HOOK PROBLEM:` and one ⚠️ line (tell the team lead / plugin owner). It sits inside the time budget (named in `SKIPPED` on a slow computer). `PG_HOOK_EOL=off` turns it off.
- **Not a replacement for the plugins' own fix.** Each new plugin version is a fresh checkout, so Guardian fixes it again until the plugin ships `.gitattributes` (`eol=lf`), which has been asked of Yagil (backlog A6). The inspector already has it (0.13.0).
- New `tests/hook-eol.test.sh` (44 checks): one-line and pretty-printed lists; Guardian, other marketplaces, `*.test.sh`, non-scripts, symlinks and installs outside the cache never touched; CRLF body behind an LF shebang; executable bit kept; byte-for-byte original; the fixed hook blocks with exit 2; read-only → `failed`, file untouched; part fixed / part failed; six fixes running at once leave every script whole; session-start line, said once, welcome item, off switch, time budget. Seven mutations caught (including the in-place rewrite the review flagged, caught by the concurrency check 3 of 3 runs).
- Independent review: 1 must-fix (in-place rewrite could empty a hook when two sessions start together → rename), 3 should-fix (cache-only + no symlinks, whole-file CR count, separate fixed / failed lines + tests) — all fixed. Adds about 0.16 s to session start on macOS with two Ono plugins installed.

## [0.7.4] — 2026-11-25

**Windows line endings: Guardian installs and reads correctly with `core.autocrlf=true`, and routes match Inspector 0.13.0** (Ekaterina's CRLF ticket on the inspector led to two Guardian bugs).

- **The plugin's files are always installed with LF** (new `.gitattributes`, the same rule the inspector has). Claude Code installs plugins with Git, and Git for Windows defaults to `core.autocrlf=true`. Until now an install on such a computer got CRLF hook scripts: the shebang reads `bash\r` (`env: bash\r: No such file or directory`), the hook never starts, and the session-start report never arrived. Reproduced with an `autocrlf=true` clone of 0.7.3; not yet confirmed on a Windows machine. This is a likely cause of the missing opener in Ekaterina's report (0.7.1), next to the hook timeout fixed there.
  - **An already-broken install is fixed only by updating to 0.7.4** (each version is a fresh checkout, so the old CRLF files are not carried over). Its opener can't run, so Guardian can't ask for the update itself: tell Windows users directly (`/plugin` → **Marketplaces** → **ono-plugin-marketplace** → **Update marketplace**, then restart).
  - New `tests/line-endings.test.sh`: every tracked text file resolves to `eol=lf`, and the start hook runs from an `autocrlf=true` clone.
- **"Where you stopped" reads CRLF documents.** In a Windows checkout every dev-plugin planning doc, bug plan, QA test plan and `AUDIT.md` has CRLF endings, and `resume-state.sh` read none of them (42 of 60 checks failed on CRLF copies). Every file parser now drops the `\r` (four of them needed it; the other two are line-start or mid-row matches and got it for consistency). The resume suite runs a second time with CRLF documents.
- **`routes.json` re-verified against Inspector 0.13.0** (closes the drift issue #47). New `/inspect-recheck <topic>` listed as an inspector alternative (re-verifies one approved topic's findings whose files changed; never approves). The new document header line sits below the H1, so Guardian's `AUDIT.md` detection is unchanged. A Hebrew folder name in the drift check is now tested.
- **`routes.json` re-verified against dev plugin 0.9.0** (single-target bug routing, non-ASCII paths). `/analyze-bug`, `pr-readiness.ts` (`ono-pr-readiness` v1) and the bug work plan's frontmatter are unchanged, so Guardian's routing and resume lines stay as they are.
- **Not adopted yet: the inspector's new `freshness` command.** It measures the checked-out branch, so on a feature branch any source change gives `REFRESH_RECOMMENDED`; Guardian measures the central branch on purpose (one refresh PR for the team, Session 17). On a CRLF checkout it also reports fresh knowledge as `REFRESH_RECOMMENDED` (its Markdown heading parser misses `\r` lines — reproduced). Guardian's git-only drift check is unaffected by line endings. Asked the inspector for a `--ref` option and the CRLF fix; Guardian switches once both ship.

## [0.7.3] — 2026-11-24

**Inspector 0.12.0 runs on Node.js, not Bun: Guardian follows** (Yagil's release for Ekaterina's `BUN NOT FOUND` ticket, YSV-404, and his five rules).

- **No more Bun warnings for Inspector 0.12.0+.** Guardian reads the installed inspector from `installed_plugins.json` (new `scripts/ono-plugin.sh inspector-runtime`). Its own `scripts/node-preflight.mjs` is the proof of 0.12.0+.
- **Older inspector without Bun → "update the inspector", never "install Bun".** This applies to the session-start TOOLS line, the first-time welcome (new item 3d) and the inspect gate's banner. All three give `/plugin` → **Marketplaces** → **ono-plugin-marketplace** → **Update marketplace**, then a restart. They also mention that 0.12.0+ needs Node.js 22.18+ / 24+. The Bun install commands are gone. An old inspector with Bun present gets no line.
- **Node.js is checked with the inspector's own preflight** when 0.12.0+ is installed (new `scripts/node-check.sh`):
  - Exit 0 with JSON → supported.
  - Exit 1 with JSON → unsupported, with its version and message.
  - Anything else (crash, no JSON, exit 0 with `"supported":false`, a hang past 3 s) → never treated as supported.
  - Without the inspector it's `node -v` against the same rule, as before (2 s watchdog).
- **One Node.js line, not two.** The dev plugin and the inspector share the version rule, so there is one TOOLS line naming whichever of them is installed ("The Ono dev plugin (0.7.7+) and the Ono Project Inspector (0.12.0+) need …").
- **No inspector runtime line when the inspector is not installed here**, at session start and in the gate. That covers:
  - not installed at all;
  - turned off in user / project / local settings;
  - installed only for another project;
  - version unknown (the inspector's own preflight explains when it runs).
- **Gate banner with 0.12.0+ and a bad Node.js:** "First fix Node.js", with the preflight's own message verbatim, plus this OS's install command for Node.js 24 or later (LTS). No Node.js at all → "First install Node.js 24 or later".
- **The refresh offer is held back only when the inspector itself can't run** (an update line, or a Node line that names the inspector). A Node line about the dev plugin alone no longer hides it.
- `dev-plugin.sh` finds its plugin through the same `ono-plugin.sh`, with no behavior change. Both hooks now honor `CLAUDE_CONFIG_DIR` for the plugins list.
- `routes.json` re-verified against inspector 0.12.0. No command or file format Guardian reads changed.
- **Startup cost:** no extra node process.
  - macOS: about +0.03 s (0.97 → 1.00 s with both plugins).
  - Windows Git Bash: expect a few hundred ms more, from two short helper scripts. The git root is looked up only when the list has project-scoped entries.
- **Independent review:** 0 must-fix, 6 should-fix and 9 nits.
  - Fixed: all should-fix items and 8 of the 9 nits.
  - Not changed: one nit asked whether the "Update marketplace" path really updates installed plugins. The Claude Code docs say it does.
  - Also fixed: a bug found while fixing those, where the combined Node line named the dev plugin twice.
  - Checks: 6 mutations, all caught.

## [0.7.2] — 2026-11-24

**The central branch is no longer asked every session** (Guy, `yes_plus_mobile_android`: "develop or master?" at the start of every session, even before a read-only PR review).

- **`develop` beside `master` decided from history.** When the remote's default is `main`/`master` and a `develop`/`dev` exists, `git-status.sh` checks whether master has any commit of its own **other than merge commits**:
  - **No, and the two differ → `develop`**, confidence high, `source: gitflow`. Release merges (develop or a release branch merged into master) don't count as master's own work, so a release doesn't flip it.
    - Guy's repo: 41 commits ahead, 0 behind.
    - `yestvos`: 3588 ahead; master's last commit is from 2021.
  - **Anything else → still unsure, the opener asks.** That covers master having real commits of its own (a stale develop, or a fresh hotfix, which look the same) and identical branches. The rule never picks master with confidence.
- **Behavior change: in these repos `develop` is now protected.** Guardian used to guess `master`, so `develop` counted as a plain work branch. Now the write guard and commit guard block file changes and commits directly on `develop`, and the opener offers a work branch, as on any central branch.
- **The employee's answer is remembered on their computer:**
  - `protected-branch.sh answer` stores it outside the repo, per repo folder. It accepts `origin/develop` for `develop`, refuses a name that isn't a branch there (so the opener never says "saved" when it wasn't), and protects the branch right away.
  - `git-status.sh` reads it right after the team's `.platform-guardian.json` (`source: answered`, high, never second-guessed as suspect).
  - So it's asked once per employee per repo folder. A separate git worktree is asked once too.
  - The employee can correct it any time ("the central branch is actually …").
  - Offering to save it for the whole team in `.platform-guardian.json` is unchanged.
- **No git questions before a read-only first task.** When the first message changes no files (reviewing a teammate's PR, a question, an explanation):
  - Behind-central, central-unclear, on-central and uncommitted changes become ℹ️ lines, and the task starts right away.
  - Before an intent that writes files, the router settles them in the opener's order.
- Not done: reading the central branch from the project's `CLAUDE.md` (free text, fragile).
- Independent review: 2 must-fix (a release merge flipped the verdict to master; a mistyped answer replaced a good one and was then ignored) + 6 should-fix, all fixed. Startup cost: the answer is read directly (no extra process); the history rule adds at most 2 `git` calls, only in a repo with both `develop` and `master`.
- The same day's report on `/analyze-bug` asking for the platform on every bug is the dev plugin's design (`commands/analyze-bug.md` step 5). It went to its owner.

## [0.7.1] — 2026-11-24

**Windows: the Bun warning was lost along with the whole opener** (ticket from Ekaterina, `YesPlusSmartTV`, Windows 11. The inspector stopped with `BUN NOT FOUND`, and Guardian had said nothing at session start).

- **Most likely cause: the start-up check ran past its 20 s limit**, and Claude Code then drops all of its output (git report, TOOLS lines, INSPECT lines). On a repo with an older-model inspection, Guardian looks for a newer inspection on the other branches, and that took up to 3 `git` calls per remote branch (≤ 200). Process starts are slow in Git Bash, so that alone could take tens of seconds. Now it's **one** `git cat-file --batch-check` call: 4.4 s → 0.4 s on a 132-branch repo (whole hook 7.1 s → 2.2 s on macOS). Same result.
- **Time budget inside the start-up check** (`PG_HOOK_BUDGET`, default 12 s). Past it, the optional checks are skipped: the branch search, project-docs freshness, PRs waiting for review, and unfinished-work list. A `SKIPPED (…)` line names them, so the opener never claims there are none (and doesn't re-run them unless the employee asks). The core is not budgeted (git report, inspect status, TOOLS lines), but it got lighter: `inspect-status.sh check` takes the central ref from the git report instead of running `git-status.sh` a second time.
- **The opener's fallback runs the full start-up check**, not only `git-status.sh`, when the report is missing. The Bun / Node.js / jq and INSPECT lines now come with it.
- **One Windows Bun command, the inspector's own:** `powershell -c "irm bun.sh/install.ps1 | iex"`, which installs in the user's folder with no admin (was `winget install Oven-sh.Bun`). Used in the opener and the inspect-gate banner.
- **No permission to install software:** the Bun line adds "ask IT, or a teammate who has Bun can run the inspector command". With Bun missing, the older-model refresh is no longer offered as "run it now" (it would stop at once). It's one ℹ️ line pointing to Bun or a teammate.
- Not changed (by choice): no extra Bun banner in the inspect gate for `refresh-recommended`. That repo isn't blocked, the start-up line covers it, and the inspector's own check stops cleanly before writing anything. Running the inspector on Node.js instead of Bun is the inspector's decision (backlog A2).

## [0.7.0] — 2026-11-23

**Works with ono-mobile-dev-plugin 0.8.0** (Yagil's answer to the 2026-11-22 handoff, A1 / A3 / A5 and the dev-plugin half of A2), following its `docs/guardian-integration.md`.

- **Pre-PR belongs to the dev plugin now.** Guardian's own `pre-pr` skill is removed, with no fallback. "Ready for PR", "what could I have broken" and similar requests go to `/ono-mobile-dev-plugin:pre-pr bug:‹key› | feature:‹name› --base ‹central›`. It refuses until the internal review is done and says what comes first. In a repo without the dev plugin, no pre-PR is required and none is run.
- **The closer asks the dev plugin whether the PR is ready.** New `scripts/dev-plugin.sh readiness` runs the plugin's read-only `ono-pr-readiness` contract v1 (`pr-readiness.ts check --contract 1 --base ‹central›`). It finds the plugin through `installed_plugins.json`: this project's entry first, then the user-wide one, from any marketplace key, with Windows paths unescaped. The plugin's own Node.js check runs first, and its message is passed on word for word. Before pushing finished work:
  - **Not ready:** no push and no PR. The closer shows each blocker in plain words and offers the plugin's `next_command` (e.g. the pre-PR), then runs the check again.
  - **Ready:** the PR is opened with the plugin's generated title and description. `dev-plugin.sh pr-body ‹dir›` writes them exactly (outside the repo, so nothing is hand-copied out of JSON), then `gh pr create --title "$(cat …)" --body-file …`. On Bitbucket, or without `gh`, the description is shown for pasting.
  - **No Ono work on the branch:** not blocked; one line suggests starting new work through the Ono flow.
  - **Plugin older than 0.8.0, Node.js missing or unsupported, or a contract mismatch:** never reported as "ready", and never replaced by a pre-PR of Guardian's own. The PR waits; only on the employee's explicit go-ahead is it opened with `--fill`, logged as `readiness: not checked`.
  - **A required document that's git-ignored:** never force-added. The employee decides about the ignore rule.

  The session log's pre-PR line comes from the check's counts.
- **The planning and review documents go into the PR** (agreed in the integration: the readiness check blocks a PR without them). New `requiredInPr` in `routing/committed-artifacts.json`:
  - bug: `bug-report.json`, `bug-work-plan.md`, `review-c‹n›.md`
  - feature: `docs/reviews/‹feature›/review.md`
  - `*-DD.md`, and the QA handoff
  - any `.md` with `doc_schema_version` + `feature:` at the top (Feature Analysis, DD, Task Breakdown, Dev Plan)

  The commit guard now lets these in with the code, also in a subfolder project. Task state, other bug files and `*.tmp` files still stay out. Unstamped legacy documents the check lists are staged by name, and the employee confirms them.
- **A teammate's PR → `/ono-mobile-dev-plugin:review-pr ‹exact URL›`.** It's read-only and pinned to one revision. No checkout and no clean tree are needed, it works from any repo, and Guardian never passes credentials. This replaces 0.6.0's `gh pr checkout` → `/review-code` → switch back. The opener's 🔎 PRs (this repo's and other repos') go straight to it. Before offering it, the router checks the plugin has it (`dev-plugin.sh has-review-pr`); if not, it asks the employee to update the plugin. `/review-code` is only for the employee's own changes.
- **Routes re-verified against dev plugin 0.8.0:**
  - the feature pipeline gains `/review-code --feature` and `/pre-pr feature:`
  - the bug pipeline gains `/pre-pr bug:` after the review
  - new `review-pr` and `pre-pr` intents
  - feature commands' Continue offers are followed like the bug flow's
  - "where was I" shows "reviewed → `/pre-pr` then QA notes" and "all tasks done → `/review-code --feature`"; older dev plugins keep the old lines
  - for a feature the employee picks, the router asks the plugin's `feature-flow.ts status`, which also sees a stale review. The fast session-start lines (no Node) stay a hint.
- **No jq warning with dev plugin 0.8.0+.** Its hooks now fall back to Node.js, which has its own TOOLS line. The jq line stays for 0.7.6–0.7.7 (and unknown versions).
- The routing notes' "Ono commands come first" line names `/review-pr` for a teammate's PR and `/ono-mobile-dev-plugin:pre-pr`. Guardian's removed pre-PR skill no longer counts as "routed".
- Still waiting on the inspector (unchanged at 0.11.3): version / date lines on its documents, audit re-check and freshness fields (A4), and the Windows `winget` line for Bun (A2). Guardian's Bun line and once-a-day manifest line stay.

## [0.6.1] — 2026-11-22

Three bug reports from one session (Guy, `yestv_aos`).

- **Ono commands come first** ("Generic review skills offered as equals"). Asked which skill had done a review, Claude listed `android-pr-review`, `/review-code` and the built-in `code-review` as equal choices. Both `[platform-guardian] Routing:` notes now end with one line when the dev plugin is installed (unknown plugins list → assumed installed):
  - Where an Ono command does the job (code review → `/ono-mobile-dev-plugin:review-code`, security review → `review-security`, a bug in the app → `analyze-bug`, pre-PR → `platform-guardian:pre-pr`), it starts through the router or as the running Ono step's next command.
  - Skills from outside the Ono plugins with the same job (`code-review`, `security-review`, `*-pr-review` …) are not offered as equal options. The dev plugin's own review skills aren't affected.
  - Asked which tool to use, Claude names the Ono command. Asked which one ran, it answers honestly: if it wasn't the Ono command, it says so and offers it.
  - A generic skill is fine when the employee asks for it instead of the Ono flow, or when the Ono command doesn't fit the repo.

  The router says the same.
- **"Review A into B" maps to `/review-code B`** while on A ("Code review bypassed Ono process"). If they aren't on A, they switch and back as for a PR review. Claude fetches first and uses `origin/B` when the local B is missing or behind. The other half of that report, no routing note on the first message, doesn't reproduce today. Since 0.5.1 the note comes on every typed message, the first one included (tested with no transcript yet). The report's quotes show Guy's later messages already carried 0.5.1-era notes, though, so a mid-session update or a misreport is possible. If it happens again, send the session transcript.
- **Bug reports: draft first, write after OK** ("report-bug writes without confirmation"). On "report a bug", Claude wrote a one-bug report from its own reading of the session and opened Finder; the employee had three bugs in mind. Now, after collecting the facts and picking the suspected component, Claude shows a short draft:
  - title, suspected component, what happened, expected
  - the one missing-fact question, if any
  - "one bug or several?"

  Nothing is written before the employee's OK. Several bugs → one file each, linked to the others, and Finder opens their folder once. Facts still come from the session (no interview).
- Checked by an independent review agent. Its 4 must-fix findings were all fixed: a "which one did you use" answer that could have been untrue, the line showing where the dev plugin isn't installed, wording that could catch the dev plugin's own review skills, and an over-sure changelog claim. So were the useful notes: running-step next command, "bug in the app", stale base branch, report-bug step order and several files.

## [0.6.0] — 2026-11-22

- **Closing a session no longer pushes the employee into a commit and a PR** (team feedback: every close asked for commit + PR, even with only logs changed). Closing isn't finishing: the closer first decides whether the bug or feature is **finished** (the employee said so, or the Ono flow reached its end this session: fix verified + reviewed, every task done and reviewed, QA notes created, an inspection completed; when the flow ended but the employee didn't say so, it asks once) or **in progress** (everything else, including a close because the session got long).
  - Only notes, logs or plugin documents changed → "nothing to commit", no question.
  - Code changed, work in progress → one optional question: a checkpoint commit (yes / no). No pre-PR check, no push, no PR.
  - Work finished → the full path as before: commit hygiene → commit → pre-PR check → push → PR.
  The long-session 💡 suggestion, the router's stage-end offer, onboarding and the employee guide say the same.
- **PRs waiting for your review at session start.** New `scripts/review-requests.sh`: open PRs where someone asked **this employee** to review (personal requests, not team ones; drafts left out), through the employee's own `gh` login. It starts together with the git fetch and has its own 3-second watchdog; no `gh`, not logged in, offline or slow → nothing shown. The opener offers them in its "what are we working on" question (at most three); a PR of this repo goes to `/ono-mobile-dev-plugin:review-code ‹PR url›`, another repo's gets its link. Guardian never approves, requests changes or comments on GitHub for the employee. Off switch: `PG_REVIEWS=off`.
- **Windows: jq and Bun lines with a Windows fix** (bug reports 2026-11-22, Windows 11 / Git Bash, `YesPlusSmartTV`). The `jq` line from 0.4.1 gave only Mac / Linux install commands. The TOOLS lines now carry the OS, and the opener gives that OS's command: Windows `winget install jqlang.jq` in PowerShell, then reopen Claude Code from a new window.
- **Bun missing → said up front.** The Ono Project Inspector runs on Bun and stops without it. When the inspector is installed and has something to run here (project not inspected, older knowledge model, or the manifest below missing), session start adds a Bun TOOLS line (Windows `winget install Oven-sh.Bun`, Mac `brew install oven-sh/bun/bun`). The inspect gate's red banner starts with "First install Bun" on such a computer, so an employee isn't sent to an `/inspect` that can only stop.
- **Inspection done but `.ono/repo-knowledge.json` missing → one ℹ️ line, once a day per repo.** An inspection made before the inspector wrote its manifest makes the dev plugin re-read the code on every analysis. The manifest is committed by design, so one `/ono-project-inspector:inspect-sync` by anyone with Bun fixes it for the whole team.
- **Project docs behind the code → offered once, as its own task** (Tom + Yagil, 2026-11-22). New `inspect-status.sh drift`: the inspector's own freshness rule (`inspection-state.ts`), in git only — no Bun, no tokens — **measured on the central branch** (its `.ono/state.json` and code), where the refresh is done: source files changed since `knowledgeHead`, inspector-owned files left out, nested projects relative to their folder, names with spaces or non-ASCII handled, only inspections through stage 3, "last updated" = when `state.json` was last committed. An employee's own branch never triggers it, a merged refresh stops it for everyone, and an unmerged `chore/refresh-project-docs*` branch on the remote silences it (no duplicate PRs). When it matters — a build / dependency / CI manifest changed, a top-level folder came or went, 30+ source files changed (`PG_DRIFT_FILES`), or a change on knowledge 30+ days old (`PG_DRIFT_DAYS`) — the opener shows once a day per repo when the docs were last updated and what changed, and offers **Refresh Project Knowledge** as a separate task: from a clean tree, on `chore/refresh-project-docs-‹date›` off the up-to-date central branch, in a PR of its own, so the team pays for it once and feature PRs never carry doc rewrites. Never automatic: the refresh re-reads code and rewrites docs (minutes, many tokens).
- PR review requests: only PRs by people in the org / repo (`authorAssociation` MEMBER / OWNER / COLLABORATOR — CODEOWNERS also requests reviews on outsiders' PRs), titles stripped of control characters and backticks, cut to 80 characters, and marked as data for Claude. The lookup has a hard bound in the hook too (a `gh` that ignores the watchdog can't hold up the opener) and its own temp folder. A picked PR is reviewed on the PR's own code (`gh pr checkout` from a clean tree, then back), not the employee's branch.
- Closer review fixes: finished work that's already committed (checkpoint commits from earlier) still gets the pre-PR check and the PR; a checkpoint commit goes through the branch step; an inspection on a feature branch doesn't make the feature "finished". The Node.js TOOLS line names the OS too (Windows: `winget install OpenJS.NodeJS.LTS`).
- Independent review agents: 7 + 5 must-fix findings, all fixed and tested; notes kept for later (Git Bash has no `pkill` — same as the existing watchdogs).
- The plugin-side parts (the dev plugin's `jq` dependency on Windows, the inspector's Windows install line, the pre-PR check as part of the dev flow, version / date headers on the inspector's documents and a way to bring audits up to date) go to the plugin owner separately.

## [0.5.2] — 2026-11-19

- **Every new task goes through the router, not just the first one** (employees still saw work done outside the Ono plugins). In 0.5.1 the routing note stopped once the session had been routed, so a second bug or task later in the same session was again handled without the plugin flow. Now, after routing, a shorter `[platform-guardian] Routing:` note stays on each typed message: new work — a different bug, feature or task, or any code change after the Ono step has finished — goes through `platform-guardian:work-router` before reading code or editing; a reply to the running step's own question (approve, continue, results, details) continues that step even when it describes a failure or a new symptom; "yes" / "continue" to a Continue? offer follows its `next_command`; questions with no change asked for are just answered; work outside the Ono flow only when the employee said so for that task or the whole session. Reviewed by an independent agent (wording risks around mid-step answers and post-step edits — fixed). Same scope as before: typed messages in a git repo, not slash commands; `PG_ROUTE_REMINDER=off` turns both notes off.
- The router's "Between stages" section says the same.
- The plugin-side part goes to the dev-plugin owner separately: the feature planning stages to offer the next step like the bug flow does (`next_command`, "Continue?"), and the code-edit permission prompt to name the right entry command when no Ono work is in progress.

## [0.5.1] — 2026-11-18

- **A task described after the opener now goes through the router** (bug report 2026-11-18, Raz, `yestv_aos`). The opener asks "what are we working on?" and hands over to `work-router`, but the answer arrives in the next message, and nothing reminded Claude then: a bug described in free text was investigated and edited directly (two wrong fixes, one a black screen), with no bug analysis, approved plan or QA handoff. Now every typed message in a git repo gets a short `[platform-guardian] Routing:` note until the session has been routed — the `work-router` or `pre-pr` skill ran, or an Ono plugin skill or command ran (typed in full or as a short form `routes.json` knows, or started by Claude). Only the transcript's own records count, not text quoted in a tool result. The note: a task goes through `platform-guardian:work-router` before reading code, investigating or editing; greetings, answers to the opener's git question, questions with no change asked for, close-out requests and questions about Guardian are just answered; a general preference for "lean" work doesn't skip it — only the employee saying they don't want the Ono flow does (asked once). Slash commands get no note; a message that starts with a pasted path (`/Users/…`) does. Checked by an independent review agent (7 findings: path messages skipped, text in tool results counted as routing, non-repo folders reminded, unprefixed skill / `SlashCommand` runs missed — all fixed and tested; the rest are notes). It's a reminder, not a block: small work with no Ono route stays possible. Off switch: `PG_ROUTE_REMINDER=off`.
- The opener says the same at its hand-off: run the router first thing in the reply that brings the task.

## [0.5.0] — 2026-11-17

Three plugins are no longer part of the Ono process (Yagil, via Tom): **`matrix-qa-plugin`** (web QA), **`matrix-studio`** (Figma design systems) and **`spec-team-toolkit`** (HLD / LLD / SPAC).

- **Removed from Guardian's `dependencies`** — Guardian now brings three plugins: `ono-project-inspector`, `ono-mobile-dev-plugin`, `ono-plugin-qa`.
- **Removed from routing and resume** — the `qa-web-matrix`, `spec` and `design-system` intents, their human-only steps, resume probes (`docs/specs/`, Matrix QA plans) and committed-artifact lists are gone. Guardian behaves as if they never existed: a request for web QA, a spec or a design system is handled like any other request with no Ono route.
- **Already installed? One notice.** Removing a dependency doesn't uninstall it (Claude Code docs: plugin dependencies). When one of the three is still installed, the session start shows a one-time ℹ️ line (once per computer, never in the same reply as the first-time welcome) with how to remove it: `/plugin` → **Installed** → **Uninstall**, or `claude plugin prune` in the Terminal app (removes only plugins installed as Guardian's dependencies; never one the employee installed themselves). Inside Claude Code it's `! claude plugin prune -y` — without `-y` it removes nothing there (not a terminal). Guardian never uninstalls anything itself.
- The 0.4.3 Matrix-QA broken-Node line is gone with it; the dev-plugin Node check (0.4.2) stays.
- **Kept on purpose (passive, never shown unless the repo has `matrix-qa.config.json`):** Guardian's write guard still leaves a Matrix QA repo's `qa/` folder alone, and the git report still notes that such a repo blocks Claude's git writes — **only while matrix-qa-plugin is installed** (unknown plugin list → assumed installed). So a team that keeps using it outside Guardian isn't broken, and after uninstalling it nobody is told their git writes are blocked.
- Docs: plugin counts (six → three), Figma MCP copies (four → two: dev, QA).
- **`node_modules/` stays blocked from commits in every repo** — it was on the never-commit list only through matrix-qa-plugin's entry; now it's in the list that applies everywhere (found by the commit-guard tests).

## [0.4.3] — 2026-11-17

- **Broken or missing Node.js + Matrix QA plugin → the opener explains the red "hook failed" lines** (bug report 2026-11-17, Android repo). The Matrix QA plugin (0.1.0) starts `node` for its guard before almost every tool call (Bash, Read, Edit, Grep …) in every repo; on a machine whose `node` crashes on start (an Intel Homebrew Node missing its ICU library) or isn't installed, every call printed "PreToolUse:… hook failed" with a raw `dyld` error and nothing said where it came from. Inside Matrix QA repos the guard is then off (a crashing hook doesn't block). Guardian now checks Node when the Matrix QA plugin is installed too, and the opener shows one ⚠️ line: where the errors come from, that work isn't blocked, and the fix (the LTS installer from nodejs.org, restart from a new Terminal window). A working old Node (e.g. 20) is fine for that plugin's guard and gets no line from it. The plugin-side fix (start `node` only in QA repos, a clear message) goes to its maintainers.
- Routes re-verified against `ono-project-inspector` 0.11.3 (its own protected-branch workflow: a working-branch gate before the first write, helpers that refuse to write on `main`/`master`/detached HEAD, and a write guard for the Inspector agent). No route change; registry artifacts unchanged. No conflict with Guardian's gate: on a protected branch Guardian still blocks the Inspector's commands first and offers `! git switch -c chore/project-inspection`; on the work branch the Inspector asks nothing. On a detached HEAD (not protected for Guardian) the Inspector's own gate now offers the branch.

## [0.4.2] — 2026-11-17

- Routes re-verified against `ono-mobile-dev-plugin` 0.7.7 (Node.js preflight in every command, complete JSON output from its scripts). No command, route or resume change (document formats changed only in version strings).
- **Node.js too old → the opener says so.** From 0.7.7 the dev plugin needs Node.js 22.18+ on the 22 line, or 24+. On anything older (or no Node at all) every dev-plugin command stops at its Node check, and an approved Bug Fix Cycle no longer skips the code-edit approval prompt. When the dev plugin is installed, the session-start hook checks the `node` on Claude Code's PATH (with a 2-second watchdog) and adds a `TOOLS:` line; the opener shows one ⚠️ line with the version found, how to upgrade in the Terminal app (nodejs.org LTS installer, or nvm, then restart Claude Code from a new Terminal window) and how to check inside Claude Code (`! node -v`). For first-time users it's part of the welcome (item 3c). Guardian itself still needs no Node.

## [0.4.1] — 2026-11-16

- Routes re-verified against `ono-mobile-dev-plugin` 0.7.6 (Bug Flow first-bug fix, hooks fail closed, `NotebookEdit` covered, main/master hook scoped to the project repo). No command, route or resume change (document formats changed only in version strings). Both hooks now allow files outside the project repo (scratch, `/tmp`); they still differ on a sibling repo and on git-ignored files (Guardian judges the file's own repo and allows ignored files).
- **`jq` missing → the opener says so.** From 0.7.6 the dev plugin's hooks block (secrets, main branch) or ask (approval) on every file change when `jq` isn't installed, on every branch. Guardian itself needs no `jq`; when the dev plugin is installed, the session-start hook adds a `TOOLS:` line and the opener shows one ⚠️ line with how to install it in the Terminal app (Homebrew, jqlang.org, or macOS 15+, which includes it). For first-time users it's part of the welcome (item 3b), not a second opener line.

## [0.4.0] — 2026-11-16

Protected branches, the inspect gate and plugin independence (Dev Plugin 0.7.5 integration review; design and reasoning in `docs/branch-policy.md`).

- **Work branch before the inspection** (deadlock: the gate blocked the employee's answer to "create a work branch?", and the inspector on `main` had its writes half-blocked by the dev plugin). On a protected branch the gate blocks the inspector's commands, for a first inspection and a refresh alike (read-only `inspect-status` excepted), and the banner starts with ① `! git switch -c chore/project-inspection` ② `/ono-project-inspector:inspect`. The only thing the gate lets through before the inspection is that exact branch command (`git switch -c` / `git checkout -b`, one command, nothing chained, not to a protected name). Plain-language requests stay blocked, so this opens no way around the inspection.
- **Guardian's own write guard** (`hooks/write-guard.sh`, `Write | Edit | NotebookEdit`): no file changes on a protected branch, meaning `main`, `master`, and the project's central branch when it's certain (`.platform-guardian.json` `centralBranch`, or detection confidence `high`, cached at session start). About 80 ms per write on a work branch. Guardian no longer relies on the dev plugin's `main`/`master` hook; both stay, on purpose.
- **Commit guard: commit or push on a protected branch → deny** (was: a permission prompt). This includes a push whose target is protected (`HEAD:develop`, `+x:refs/heads/main`, `:develop`). `git switch -c x && git commit` is judged on `x`.
- **Claude can't start the Inspector on a protected branch either** (`Skill` / `Agent` / `SlashCommand` → deny, except `inspect-status`). The gate only sees what the employee types.
- **QA plugins keep their own git flow**: the ono-plugin-qa QA repo and matrix-qa's `qa/` folder aren't blocked (the employee reviews and commits there by design). Never blocked either: `~/.claude`, git-ignored files, a brand-new project with no commits yet.
- Hardened after three independent review agents: push through `heads/main`, `--all`, `--mirror`, subshells, `if`/`env`, line breaks and `checkout -` are all caught; branch names compare case-insensitively (`Main` is `main` on macOS); a commit or push the guard can't read gets the permission prompt. Details: `docs/branch-policy.md` → Review.
- **Inspector missing or turned off** → the banner gives the install / enable line, and a command that doesn't exist no longer opens the gate.
- Routes re-verified against `ono-mobile-dev-plugin` 0.7.5 (nested-project knowledge only; no command, hook or document-format change).
- One definition of "protected branch" for every hook: `scripts/protected-branch.sh`. Router: a work branch for every intent that writes files, not only dev. Opener: `.platform-guardian.json` is written after the work branch exists.

## [0.3.7] — 2026-11-16

- Routes re-verified against `ono-project-inspector` 0.11.2 — the fixes for the tester report (agent can run its own flow, Bun preflight, project root below the git root, same layout Guardian 0.3.6 already supports). No route changes; inspector registry artifacts unchanged.

## [0.3.6] — 2026-11-15

- **Projects in a subfolder of the git root** (tester bug, `yestvos/YesTVOS/`): Guardian looked for the inspector's outputs only at the git root, so a complete inspection was reported `missing` and its new `docs/project/capabilities.md` was refused as a stray document. The inspect gate, resume and the commit guard now find the project folder — the nearest folder from the session folder up to the git root holding the inspector's `AUDIT.md`, or the single subfolder (≤ 4 levels) holding `.ono/state.json` (`inspect-status.sh root`) — and allow inspector outputs under it. Two inspected subfolders with the session at the root aren't guessed. The empty "missing ()" detail is gone.
- **Opener: one question per message** (tester report: work-branch name + inspection refresh offer + "what are we working on" arrived together). Git decisions first, one at a time; then the refresh offer (never while still on the central branch — the refresh writes files); then "what are we working on".

## [0.3.5] — 2026-11-15

- **The inspect gate can't drift from the inspector again.** `check-routes.sh` (every PR + the daily drift job, which opens an issue) now compares Guardian's "inspection complete" files and "older knowledge model" files with the inspector's own `skills/registry.json` (`produces` of artifact-completed inspection stages, minus `knowledgeModel` artifacts). A new required or knowledge-model artifact in a future inspector release is reported as `INSPECT DRIFT` before it can wrongly block employees. The lists live in one place (`inspect-status.sh` `STAGE_ARTIFACTS` / `MODEL_ARTIFACTS`); `resume-state.sh` reads the same list.
- Routes re-verified against `ono-project-inspector` 0.11.1 (docs: `/inspect` refresh triggers aligned with 0.11.0) — no route changes; registry artifacts unchanged.

## [0.3.4] — 2026-11-15

Guardian now handles two situations itself that used to need the maintainer (both from the YesPlusSmartTV report):

- **Suspect main-branch detection → asks once, saves for the team.** `git-status.sh` no longer trusts the remote's default blindly: an unusual default (a feature / staging branch such as `Back-key-on-Webos-stg`) while `develop` / `dev` / `main` / `master` exists, or a branch more than 1000 commits ahead of the detected central (`PG_SUSPECT_AHEAD`), is reported low-confidence + `central-ambiguous`. The opener says why, asks once which branch is the main one, and offers (recommended) to write `.platform-guardian.json` so nobody on the team is asked again. `dev` is now a recognized main-branch name. An override is never second-guessed.
- **Older-model inspection → Guardian offers the refresh itself.** When the inspection is complete but predates the current knowledge model, the opener offers to run `/ono-project-inspector:inspect` → Refresh Project Knowledge right away (yes / later); the outputs go into the employee's next PR so the whole team gets the current model. `inspect-status.sh elsewhere` finds a complete current-model inspection sitting on another remote branch and mentions it as FYI (merging another branch stays a human decision) — also in the gate's context when a project is blocked.

## [0.3.3] — 2026-11-15

- **Every commit and push needs the employee's OK** (tester bug: after the employee picked an inspector option, Claude committed on its own — the guard denied the non-code files, then Claude re-ran with `PG_INCLUDE_FILES=1` by itself). The commit guard now returns a permission prompt (`ask`) for every `git commit` and `git push` ("approve only if you asked for it"), and for every `PG_INCLUDE_FILES=1` add of non-code files — the flag alone no longer lets files in; the employee confirms them. Denials (secrets, non-code files without the flag) still win. None of the Ono plugins commit on their own (dev plugin: "never creates a git commit"), so the only prompts are Guardian's close-out and Claude-initiated commits.
- **Inspect gate: an inspection made with an older inspector knowledge model is complete, not "partial"** (tester bug: `YesPlusSmartTV` blocked for a missing `docs/project/capabilities.md`). Per the inspector's registry, a `knowledgeModel` artifact's absence "never reopens an otherwise complete stage" (`inspection-state.ts` skips it). `inspect-status.sh` now requires only the stage artifacts and returns `done` + `refresh-recommended`; the opener shows a one-line, non-blocking 💡 "Refresh Project Knowledge" hint. Same split in `resume-state.sh`.

## [0.3.2] — 2026-11-15

- **Resume knows the dev plugin 0.7.4 half-started bug plan.** 0.7.4 writes the Bug Work Plan right after the platform / device-type confirmation, so an interrupted `/analyze-bug` keeps its routing (the fix for the tester's "platform detected again after /clear" bug). Guardian's resume no longer shows that draft as "waiting for approval — your step": it says *analysis in progress, platform ‹p› / ‹d› already confirmed* → `/analyze-bug ‹key›` continues with no new detection.
- Routes re-verified against `ono-mobile-dev-plugin` 0.7.3 (better tvOS / React Native detection) and 0.7.4 — no route changes.
- Routes re-verified against `spec-team-toolkit` 0.6.1 (`lld-web-backend-spec`: capabilities, readiness table, source-reading rules) — same skills, no route changes. Close-out timing wording follows 0.7.4 (the analysis resumes; routing is no longer lost).

## [0.3.1] — 2026-11-15

- **No close-out in the middle of a plugin step** (tester bug: closing mid-analysis made the next session re-detect the platform and re-run the analysis). The 💡 session-length suggestion now waits until the running Ono plugin step has saved its result. If the employee closes mid-step anyway, the closer first says plainly what would be redone and recommends finishing; on "close anyway" the log records what was already confirmed (e.g. platform / device type) so the next session can tell them. The plugin-side fix (persisting a confirmed routing before the plan exists) is with the dev-plugin owner.

## [0.3.0] — 2026-11-15

- **⛔ Inspect gate (Ono rule: every project is inspected first).** New `hooks/inspect-gate.sh` on `UserPromptSubmit` and `UserPromptExpansion` + `scripts/inspect-status.sh`. If the project hasn't been through the Ono Project Inspector (stages 1–2: `AUDIT.md`, `CLAUDE.md`, `docs/project/*`), every message and Ono plugin command is **blocked** with a red ⛔🚨 banner: run `/ono-project-inspector:inspect`, or — only with a manager's approval — type the exact sentence `I have manager approval to work without inspect` (Hebrew: `יש לי אישור מנהל לעבוד בלי inspect`), which opens the repo for that day (recorded locally, never in git). Started-but-unfinished inspections and branches older than an inspected central branch get their own instruction. The inspector's own commands, Guardian's and built-ins stay open. `.platform-guardian.json` `"inspectRequired": false` exempts a repo (committed → reviewed).
- The inspector's outputs (`AUDIT.md`, `CLAUDE.md`, `docs/project/**`, `audits/**`, `.ono/state.json`, `.ono/repo-knowledge.json`) are now **committed** by default (exception to "only code") — the gate reads them, so the team must share one inspection.
- Routes re-verified against `ono-mobile-dev-plugin` 0.7.2 (fix for the deferred-reproduction QA-handoff block found in Guardian testing) — no route changes.

## [0.2.9] — 2026-11-12

- Routes re-verified against `ono-mobile-dev-plugin` 0.7.1 (its fix for `REPOSITORY_UNAVAILABLE` in large repos, found in Guardian testing) — no route changes.

## [0.2.8] — 2026-11-11

- **Bug reports:** new `platform-guardian:report-bug` skill. When something breaks in Guardian, an Ono plugin or Claude Code ("report a bug", or Claude offers it after spotting a tool bug), it writes one organized report — summary, exact error, expected, steps, findings with `file:line`, workaround, suspected component — plus an Environment section from `scripts/bug-report.sh` (Claude Code, Guardian and every Ono plugin's version, macOS, repo, branch, git state). Saved under `~/.claude/platform-guardian/bug-reports/`, never in the repo; Finder opens with it selected so the employee can send it to the maintainer. The closer offers it once if a tool bug happened and no report was written.

## [0.2.7] — 2026-11-10

- **Commands the employee types are given with their full name** — `/ono-mobile-dev-plugin:verify-fix-cycle bug:KEY`, not `/verify-fix-cycle` (tester bug: the short form didn't run, so the employee hit an unknown command on a human-only approval step).

## [0.2.6] — 2026-11-10

- **Only code goes into a commit, in every flow** (tester bug: two bug fixes pushed MD + JSON files that didn't belong in the PR). The commit guard now leaves new documents, data and plugin working files out — `.json` / `.yaml` included, and the Ono plugins' own documents (bug work plans, task state, planning docs, reviews, spec drafts, inspector reports) too. They stay on disk, never deleted or `.gitignore`d. A file goes in only when the employee asks for it (`PG_INCLUDE_FILES=1 git add <path>`) or the project lists it in `.platform-guardian.json` `"commitPaths"`. The session closer shows ✅ will commit / ⏸️ stays out.
- **Pre-PR check before every PR:** new `platform-guardian:pre-pr` skill (one-page PDF of what the change could break, outside the repo, never committed). The closer runs it automatically before push + PR; **skip** skips it; not run in QA repos or for docs-only changes. Also on request: "ready for PR", "what could I have broken".

## [0.2.5] — 2026-11-10

- **First-time welcome no longer buries the tour offer** (first tester bug): the first reply is only the welcome + the tour offer, as its last line, and waits. Git questions, the branch choice and "what are we working on" come after the employee answers yes/later — before, they followed the offer in the same message and the tester almost missed the tour.
- Docs: one-page employee guide, `docs/employee-guide.md`.

## [0.2.4] — 2026-11-09

- Routing: spec-team-toolkit 0.5.0 renamed `lld-web-figma-spec` → `lld-web-backend-spec` (one integrated web LLD for frontend, backend and QA) — the `spec` route follows it. Caught by the routes check.

## [0.2.3] — 2026-11-09

- Repo renamed `yes-platform-guardian` → `ono-platform-guardian`: manifest `repository`, clone commands and the drift-issue script point to the new name (GitHub redirects the old one).

## [0.2.2] — 2026-11-09

- Branding: **OnO Platform Guardian** — the first-time welcome uses the name; yes+ logo and footer removed from the README (manager's request).

## [0.2.1] — 2026-11-09

- **Updates reach employees:** first-time welcome and the tour's cheat sheet give the one-time auto-update setup (`/plugin` → Marketplaces → ono-plugin-marketplace → Enable auto-update) — off by default for org marketplaces; managed settings turn it on org-wide (`docs/rollout.md`).
- CI: `scripts/check-version-bump.sh` fails a PR that changes plugin files without raising `plugin.json`'s version — Claude Code updates installed copies only when it goes up.
- Daily drift check (`.github/workflows/drift.yml`, was weekly): the six Ono plugins vs. `routes.json`; drift opens one GitHub issue assigned to the maintainer (`scripts/report-drift.sh`), closed automatically when back in sync.
- Onboarding wording: the git check shows on the first message; no trigger word; every step says exactly what to type.

## [0.2.0] — 2026-11-09

- **Onboarding** 🎉: first session on a computer opens with an emoji welcome and offers an interactive 3-minute tour (`skills/onboarding`, 5 steps) — how a session starts, routing by plain words (demo, starts nothing), what it never does for you (approvals, commit guard), closing, cheat sheet. Offered once: the SessionStart hook writes `~/.claude/platform-guardian/.state/onboarding-offered` when it injects the offer; `onboarding` re-runs it on request; `PG_ONBOARDING=off` disables it.
- Fetch timeout is a watchdog timer (exactly 5 s; the old sleep-count loop drifted to ~7 s on slow machines).
- Opener: "numbers may be out of date" whenever the fetch failed; open once per session (not after `/compact`); your-step items aren't offered as "continue". Router: approval requests answered directly; disabled vs missing plugin; asks for a missing bug key / feature name; a "yes" never runs a human-only step. Closer: asks before push / PR.
- In the org marketplace (`ono-plugin-marketplace` 1.6.0). Live test runs through the real install (`docs/tester-guide.md`).

## [0.1.0] — 2026-11-09

- Plugin skeleton: manifest with dependencies on all six org plugins (incl. matrix-qa-plugin and matrix-studio) (bundle pattern — installing Guardian installs them).
- Goal redefined as the single entry-point router: `docs/vision.md`.
- July MCP / 7-phase plan archived under `archive/2026-07-mcp-plan/`.
- Session opener (G1): `scripts/git-status.sh` (JSON git report vs. the central branch, bounded non-interactive fetch, fails open, bash 3.2, no jq), `scripts/session-log.sh` (local per-branch session log), SessionStart hook on `startup|clear`, `session-opener` skill, optional `.platform-guardian.json` (`docs/project-config.md`). Tests: `tests/run-all.sh`.
- Router (G2): `routing/routes.json` (intents → Ono plugin commands, human-only list, resume probes, git guards), `skills/work-router`, `scripts/check-routes.sh` drift guard.
- Closer (G3): `hooks/prompt-submit.sh` session-length signal (real context tokens), `skills/session-closer` (hygiene → commit → push → PR, local session log, `/clear`), `routing/committed-artifacts.json`. Git report gains `guards.matrixQa` / `guards.onoQaCommitBlocked`.
- Commit guard (G3.5): `hooks/pre-tool-use.sh` — on `git add` / `git commit`, new files on a `neverCommit` list are denied and stray working files (`.md`, `.log`, `.html` … not on any `commit` list) need the employee's OK. `PG_COMMIT_GUARD=off` disables it.
- Live-test kit for G1.7: `docs/live-test.md` + `scripts/live-test-setup.sh` (test repos, `pg/*` branches, versions, installed Ono plugins, hook timing — one command).
- Minimum Claude Code version: 2.1.140 (`docs/rollout.md`).
- Resume (G2.3): `scripts/resume-state.sh` lists unfinished work from the Ono plugins' own documents — dev features + bugs, ono-plugin-qa, matrix-qa-plugin (exact `mqa.mjs` fingerprints), inspector, specs in `docs/specs/` — with the next step; injected by the SessionStart hook. Formats: `docs/resume-state.md`. `PG_RESUME=off` disables it.
- Fix: `git-status.sh` reported a bogus upstream `"@{u}"` on branches without one under git ≥ 2.4x (found by the Linux CI run).
- CI: `.github/workflows/ci.yml` — tests on macOS bash 3.2 and Linux, and a weekly `check-routes.sh --strict` against every plugin the marketplace lists (`scripts/fetch-org-plugins.sh`).
- Decisions: specs saved to `docs/specs/<feature-slug>/`; `design-system` intent (matrix-studio); QA routing picks mobile/TV vs web from the task.
