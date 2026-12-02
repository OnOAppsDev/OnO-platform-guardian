# Platform Guardian — Backlog

Last updated: 2026-11-29

Goal and design: `docs/vision.md`. Ecosystem state the router depends on: `docs/ecosystem-status-2026-11.md`.
The July plan (MCP server / 7-phase gate / Repo B) and its backlog are archived in `archive/2026-07-mcp-plan/`.

Each item is scoped to one session (~2–3 hours) unless noted. Estimate for G0–G4: **7–11 sessions** + a 1–2 week pilot. Re-estimate after G1.

---

## G0 — Reset (1 session)

- [x] **G0.1: Ecosystem status refresh** — 6-repo diff vs. July baseline. Output: `docs/ecosystem-status-2026-11.md`.
- [x] **G0.2: Archive the July plan** — `archive/2026-07-mcp-plan/`.
- [x] **G0.3: Vision document** — `docs/vision.md`: north star, session flow, git policy, routing principles, non-goals, feasibility notes.
- [x] **G0.4: Plugin skeleton** — `claude plugin validate .` passes; deps on all six org plugins (Matrix plugins added 2026-11-08 per G3.6). repo root becomes the plugin: `.claude-plugin/plugin.json`, `hooks/`, `skills/`, `scripts/`, `tests/`. Matches org conventions (`ono-mobile-dev-plugin` layout, author "Ono Apps").
- [x] **G0.5: Feasibility — org-wide install** — Confirm Claude for Organizations managed settings can force-add the marketplace and enable all plugins. Record result in `docs/vision.md`. **Result: feasible** — plugin `dependencies` (bundle) + managed `enabledPlugins`; mods for context %. See vision "How it is built".

## G1 — Session opener (1–2 sessions)

- [x] **G1.1: `scripts/git-status.sh`** — Deterministic JSON: repo?, current branch, central branch (detected: origin HEAD → `develop` → `main` → `master`; project override), ahead/behind vs. central after `git fetch`, dirty files, on-central-branch flag, detection confidence. Fails open outside git.
- [x] **G1.2: SessionStart hook** — Runs on `startup` (and `clear`); injects the git report + opener instructions as context.
- [x] **G1.3: `session-opener` skill** — Greets, presents git state. Behind central → ⚠️🚨 warning, make sure the employee understands, explain options (merge / rebase / continue as-is), and **wait for their decision** — never auto-update. Unsure of central branch → ask which branch to branch from. On the central branch → offer to create a work branch.
- [x] **G1.6: Read last session-log entry** — Opener reads `~/.claude/platform-guardian/<repo>/<branch>.md` (local, never in git) and starts with "last time you stopped at …".
- [x] **G1.4: Project config** — Optional `.platform-guardian.json` in the work repo (central branch override, team/role). Absent = auto-detect. Done: `centralBranch` read by the script; `team`/`role` reserved for G2 — `docs/project-config.md`.
- [x] **G1.5: Tests** — Script tests against throwaway git repos: clean, dirty, behind, ahead, diverged, detached HEAD, no remote, `develop` vs `main`. Done: `tests/run-all.sh` — 71 checks, mutation-checked, bash 3.2.
- [ ] **G1.7: Live test on the test machine** — **2026-11-09: runs through the real marketplace install; hand the tester `docs/tester-guide.md` (incl. §0b onboarding).** — Kit: `docs/live-test.md` (fill and paste back). Install Guardian there (never here); verify the hook fires on startup and `/clear`, the report reaches the model, and the opener handles behind / on-central / ambiguous / clean. Check hook latency with a real remote. **Shortened 2026-11-08:** `scripts/live-test-setup.sh <app-repo-url>` makes the test repos + `pg/*` branches and fills the §0 table (versions, installed Ono plugins, hook time) — ~35 min of model-behavior checks remain. **Simulated 2026-11-09** (hooks/scripts on throwaway repos + model replies from the injected context, no install): fetch cap drifted to ~7 s → fixed (watchdog); offline opener said "up to date" → fixed; router/closer wording fixes; row 1.8 corrected. Tester hand-off: `docs/tester-guide.md`.

## G2 — Router (2–3 sessions)

- [x] **G2.1: Routing map** — From the fresh org repos (latest branch): intent (bug / feature / QA mobile / QA web / spec / repo onboarding / release) → plugin → entry command → human-only commands (`disable-model-invocation`). Stored as data (`routing/routes.json`), versioned with the plugins. Done: 11 intents, human-only list, resume probes, git guards — from the 5 plugins at their latest `main`.
- [x] **G2.2: Intent intake** — "Bug, feature, testing, spec? Tell me what we're doing" → classify → confirm → start the right command. Done: `skills/work-router`; the opener hands over to it.
- [x] **G2.3: Resume in-progress work** — Read each plugin's state → "you're at stage X of feature Y". Done: `scripts/resume-state.sh` (bash 3.2, no jq/node, <1s) — dev features (typed by frontmatter keys, task-state progress) + bugs (work plan → tasks → verification → review → handoff), ono-plugin-qa (plan → coverage → build → scope → functional run → readiness → sign-off), matrix-qa-plugin (exact `mqa.mjs` fingerprints, cross-checked with node), inspector (`AUDIT.md`), specs in `docs/specs/`. Injected at SessionStart; probes in `routes.json` stay as fallback. Formats: `docs/resume-state.md`. Not covered (by design): specs saved outside the repo (MGA-68), web LLDs (no status field), Matrix runs (git-ignored), ono smoke/regression detail (→ `/qa-readiness`).
- [x] **G2.4: Missing-plugin detection** — Required plugin not enabled → show the exact install command. Done (in the router skill).
- [x] **G2.5: Drift guard** — Detect when a plugin's commands no longer match `routes.json` (plugin version bump). Done: `scripts/check-routes.sh <plugins-dir> [--strict]` — 43 refs verified against the org repos; in CI weekly + on every PR via `scripts/fetch-org-plugins.sh` (`.github/workflows/ci.yml`).

## G3 — Session closer / context manager (1–2 sessions)

- [x] **G3.1: Session-length signal** — UserPromptSubmit hook measuring transcript size; threshold → close-out suggestion. Also trigger on task/stage completion. Done: `hooks/prompt-submit.sh` reads real context tokens from the transcript `usage`; default 120k, then every +40k (`PG_CLOSEOUT_TOKENS` / `PG_CLOSEOUT_STEP`). Stage completion → router skill.
- [x] **G3.2: Git close-out** — Commit what belongs; **never push to the central branch without a PR**; ask target branch + reviewers; open PR. Done: `skills/session-closer`; in QA repos whose plugin hooks block Claude's git writes (`guards.*` in the report) it hands the commands to the employee.
- [x] **G3.3: Close-out = session log + plain-language summary + `/clear`** — Guardian's own close (no personal-ritual scores/retros): write the local session-log entry (date · branch · what we did · where we stopped · next step · open PR), give a short plain-language summary, then tell the employee very clearly: everything is saved, run `/clear`, start a new session.
- [x] **G3.4: Committed-artifacts allowlist** — From the 6 org repos (latest branch): which files each plugin intends to be committed (inspector outputs, dev planning docs, QA plans, …) → `routing/committed-artifacts.json`. Done (commit / neverCommit / doNotTouch per plugin).
- [x] **G3.5: Commit hygiene** — At close-out and before `git add`/`commit`: new untracked files not on the allowlist → ensure in `.gitignore` (change goes via the employee's PR); PreToolUse guard warns/blocks staging non-allowlisted new files. No blanket `*.md` ignore. Done: close-out hygiene in the closer skill + `hooks/pre-tool-use.sh` (PreToolUse on Bash: `git add --dry-run` with the same args + staged new files → `neverCommit` = deny, stray working files = ask, source = silent; 53 tests, mutation-checked).

- [x] **G3.6: Decisions needed (user)** — **Superseded 2026-11-17 (0.5.0):** matrix-qa-plugin, matrix-studio and spec-team-toolkit removed from Guardian (Yagil). Original: — (a) ~~Where do specs live?~~ **Decided 2026-11-08:** `docs/specs/<feature-slug>/` in the work repo, committed; `.html` previews not (routes.json `spec.saveTo`, allowlist). (b) ~~Matrix plugins?~~ **Decided 2026-11-08 (user):** every org plugin is part of the process — `matrix-qa-plugin` (QA team, web) and `matrix-studio` (designers, Figma design systems) added to `dependencies`; the router picks the QA plugin from the nature of the task and asks only when unclear.

## G4 — Rollout (1 session + pilot)

- [x] **G4.1: Register in `ono-plugin-marketplace`** — **Done 2026-11-09:** [marketplace #4](https://github.com/OnOAppsDev/ono-plugin-marketplace/pull/4) merged (1.6.0); public entry verified without credentials. History: (closes MGA-11) — PR to the org repo; ask before opening. **Prepared:** local branch `add-platform-guardian` in the marketplace clone (entry, 1.6.0, README, CHANGELOG; validates). **Unblocked 2026-11-09:** PR #3 merged, repo public (install verified without credentials); branch is current with marketplace `main`. **PR opened 2026-11-09:** [marketplace #4](https://github.com/OnOAppsDev/ono-plugin-marketplace/pull/4). Order changed (user): merge first, then the live test runs through the real marketplace install (`docs/tester-guide.md`) — `docs/rollout.md`. Local branch also notes the minimum Claude Code version (2.1.140).
- [ ] **G4.2: Managed settings** — Org-wide marketplace + plugin enablement (per G0.5 result). **Prepared:** exact JSON + Owner steps in `docs/rollout.md`. Owners: **Magen and Yagil** (2026-11-09) — they apply the JSON in `docs/rollout.md` (includes `autoUpdate: true`, so every employee's plugins update by themselves).
- [x] **G4.5: Minimum Claude Code version** — Done 2026-11-08: **2.1.140** (plugin.json dependencies when the marketplace entry omits them 2.1.110; auto-update installs missing deps 2.1.116; managed marketplace auto-update persisted 2.1.140). In README + `docs/rollout.md`.
- [ ] **G4.3: Pilot** — One team, 1–2 weeks; collect friction; fix.
- [x] **G4.4: README rewrite** — Done 2026-11-08. — Reflect the router product (install, session flow, routing table). Current README describes the archived plan.

## Waiting on plugin owners (2026-11-22)

Sent to Yagil 2026-11-22: handoff + addendum (A1–A5). Check his repos with `git log --all --since=…` in `~/Projects/OnO Marketplace/`; each item ships as its own Guardian release.

- [x] **A3 — Pre-PR in the dev flow** — dev plugin 0.8.0 `/pre-pr` + readiness contract; Guardian 0.7.0 routes to it, the closer queries `ono-pr-readiness` v1, own `skills/pre-pr` removed (no fallback, per `docs/guardian-integration.md`).
- [x] **A1 — Dev plugin without jq on Windows** — 0.8.0 falls back to Node; Guardian 0.7.0 shows the jq line only for 0.7.6–0.7.7.
- [x] **A2 — Bun on Windows.** **Done 2026-11-24:** inspector 0.12.0 dropped Bun (Node.js only, its own `node-preflight.mjs`); Guardian 0.7.3 follows Yagil's five rules (no Bun lines for 0.12.0+, "update the inspector" for older, preflight decides Node, one shared Node line, nothing when the inspector isn't installed). Open: Ekaterina confirms Refresh Project Knowledge completes on 0.12.0. Dev-plugin half done in 0.8.0 (`inspectionWithoutManifest` → one line recommending `/inspect-sync`).
- [x] **A4 — Inspector document freshness.** **Done in Guardian 0.7.6 (2026-11-25):** `inspect-status.sh drift` asks the inspector's `freshness --ref <central commit>` (0.14.0+, contract v1 checked on every call) and keeps its git-only check as the fallback (older inspector, no/unsupported Node, crash, timeout, unexpected shape). Guardian keeps the central branch, thresholds, once-a-day pacing and the pending-refresh check. Still open from the original plan: audit staleness in the once-a-day line; the refresh cost (tokens / minutes) in the offer.
- [x] **A6 — `.gitattributes` in the dev plugin and ono-plugin-qa (2026-11-25).** **Closed 2026-11-26:** Yagil dropped the QA Plugin 0.11.1 patch ("no changes to QA Plugin required") — the QA team works on Macs, and Guardian 0.8.0's `hook-eol.sh` skips ono-plugin-qa on purpose. Accepted risk: on a Windows machine the QA plugin's git-write guard still won't start. Confirmed on Windows for Guardian (Ekaterina: 0.7.3 had CRLF in all 36 `.sh`, no opener; 0.7.4 LF, opener appears). An `autocrlf=true` clone of dev plugin d6da907 (5 hook scripts) and ono-plugin-qa 620dc64 (git-write guard) gives the same `bash\r` shebang, reproduced on macOS only. Email 2 to Yagil. **Confirmed on Windows (2026-11-25):** Ekaterina's installed dev 0.9.0 (4 hooks) and QA 0.11.0 (git-write guard) are CRLF on every line → email 3 to Yagil. **Guardian 0.7.5 fixes installed copies at session start** (`scripts/hook-eol.sh`). **Dev plugin 0.9.1 (2026-11-25) ships `.gitattributes`** — verified: an `autocrlf=true` clone has 0 CR in all 5 hook scripts. Open: ono-plugin-qa (owner Magen; Yagil asked for his approval).
- [x] **Dev Plugin 0.9.3 (Yagil, announced 2026-11-26)** — from the PR #67 review + Guy's yestv_aos run: `YesTv/tv/build.gradle:153` `File(current.parentFile, aabName)` (an output rename) blocks automatic routing forever (email 5); case-insensitive / canonical paths in `block-main-branch-changes.sh` (Windows case variants, 8.3, trailing dot, ADS), code-file classification in `require-approval-before-code.sh`, `.ENV` in `scan-for-secrets.sh`, routing-freshness edge cases. When it lands: `check-routes.sh --strict`, re-run the `SCRATCHPAD/DEV092` case repro (must exit 2), check `.ENV` + `X.TS`, update CHANGELOG "re-verified against". **Done 2026-11-29:** 0.9.3 merged 2026-11-27 (PR #68 @ `a25dd9a`, independently reviewed); Guardian 0.8.2 verified against it. Left in 0.9.3: a DEV-12 regression (`.env` anywhere in the path → `app.environment.ts` with `token = process.env.X` is blocked).
- [ ] **Dev 0.9.4 / 0.9.5 (2026-12-02)** — 0.9.4 (PR #69 @ `aa195c8`): DEV-12 `.env` fix, DEV-17 Unicode, DEV-18 CI history; Guardian surfaces unchanged (check-routes 0 errors) → merged 2026-12-02 (`e2c07a9`), Guardian 0.8.5 verified against it. Routing freshness (Guy: `.platform-guardian.json` / `.gitignore` / version bumps in `build.gradle` re-ask the platform) → Yagil, separate release. DEV-16 → 0.9.5: Guardian answers sent (helper allowance, approval-vs-continue is instruction-only today, resume-state reads `status` directly → must use `feature-flow.ts` / `approval_request`, hook-recorded human approval proposed); Guardian release coordinated with 0.9.5.
- [ ] **Waiting on Yagil after 0.9.3 (email 2026-11-29)** — (1) fix the DEV-12 `.env` false positive; (2) DEV-15 confirmed in Guy's real yestv_aos (Guy: `/inspect-sync`, then `/analyze-bug`); (3) the cause of the stale CLAUDE.md fingerprint (old Inspector manifest); (4) DEV-16 shared approval policy → then Guardian's "your step" lines change to "approve in the flow"; (5) 0.9.4 non-blocking list (Pods / Flutter xcconfig asks forever, Lottie `res/raw/*.json`, Unicode extension, old gaps); (6) Owners apply the managed settings (G4.2).
- [x] **`/approve` proposal (Yagil's call, sent 2026-11-26)** — from Raz's report (yestv_aos): approving the FA / DD / TB / Dev Plan means editing YAML by hand, because the model may never set `status`. Proposed: a human-only `/approve <feature> [fa|dd|tb]` that sets `approved` + who/when. If he ships it: point the router's "your step" lines at it. **Superseded 2026-11-27:** Yagil proposes DEV-16 instead — the bug flow's chat approval (`work-approval.ts`) extended to the feature flow (planned 0.9.4, moved to 0.9.5); agreed. Guardian 0.8.2 already names the bug-flow approval as the exception to "never flip status".
- [x] **A5 — teammate PR review** — not `--pr`: 0.8.0 ships `/review-pr <URL>` (read-only, no checkout); Guardian 0.7.0 routes the opener's 🔎 PRs there.
- [x] **Live-verify 0.8.0's open gates** (Yagil's "Known limitations"): `/review-pr`'s forked read-only agent + guard hook, real `gh` / Bitbucket reads, `${CLAUDE_PLUGIN_DATA}` = the data dir `pr-readiness.ts` finds. First real PR through the new closer path on a team machine. **Done 2026-11-26 (user):** the developer setup without the QA plugin works (Guy on Mac, Ekaterina on Windows); remaining issues are the dev plugin's → 0.9.3 / `/approve` above.
- [ ] **Optional, org Owners (Magen, Yagil):** `anthropic-skills:android-pr-review`'s description claims every code review in an Android repo, competing with `/review-code`. Narrow it or turn it off org-wide. Guardian 0.6.1 already handles it with the precedence line.

## Later

- Cross-plugin feature view (one feature across spec → dev → QA → release).
- Ecosystem health checks (CI, pinning, contract drift — MGA-12/13/60/62/63/66..77).
- Spec / Figma currency check.

---

## Ecosystem gaps that affect the router

Owned by the plugin repos, not Guardian — tracked in `docs/ecosystem-status-2026-11.md`. The ones Guardian depends on:

- **MGA-35/36** — inspector's bun scripts may not run from its agent → `.ono/repo-knowledge.json` may be stale/missing; G2.3 needs a fallback.
- **MGA-68** — spec-team-toolkit writes specs outside the repo → G2.3 cannot resume spec work from repo state.
- **MGA-71** — ono-plugin-qa git hook may block commits in any "qa"-named folder → can collide with G3.2 close-out.
- **MGA-73** — two QA plugins, two state schemas → G2.3 needs two adapters.
