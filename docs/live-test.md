# Live test (G1.7) — run on the test machine

Goal: prove Guardian works inside a real Claude Code session, not just in unit tests. About 35 minutes. **Never on the development machine.**

New to this? Start with the one-page [`tester-guide.md`](tester-guide.md).

Fill the **Result** column as you go (✅ / ❌ + one line of what you saw), then paste this whole file back into a session in this repo — every ❌ becomes a fix.

---

## 0. Setup (once)

**Install Guardian exactly the way every employee will** — in Claude Code:

```
/plugin marketplace add OnOAppsDev/ono-plugin-marketplace
/plugin install platform-guardian@ono-plugin-marketplace
```

| # | Check | Expected | Result |
|---|---|---|---|
| 0.1 | `claude --version` | 2.1.140 or newer | |
| 0.2 | The install above | Succeeds with no GitHub sign-in or error | |
| 0.2b | `/plugin` → **Marketplaces** → **ono-plugin-marketplace** → **Enable auto-update** | The option exists and turns on | |
| 0.3 | `/plugin` → installed plugins | `platform-guardian` **plus the three** Ono plugins (ono-project-inspector, ono-mobile-dev-plugin, ono-plugin-qa) — the three came with Guardian | |

Quit Claude Code, then download the test kit (the setup script and this checklist — not loaded as a plugin):

```bash
git clone https://github.com/OnOAppsDev/ono-platform-guardian.git ~/pg-test/guardian
```

Test repos + the automatic checks, in one command (any Ono app repo you can clone; add its central branch if it isn't `develop`):

```bash
~/pg-test/guardian/scripts/live-test-setup.sh <an Ono app repo URL>
```

It creates `~/pg-test/app` (on `develop`, plus the branches `pg/behind` and `pg/clean` that §1 uses) and `~/pg-test/scratch` (no remote), then prints the table below — filled in, including the §6.1 hook time. Paste it over this one. Safe to re-run.

| Item | Value |
|---|---|
| Claude Code version | |
| OS | |
| Ono plugins installed (`/plugin`) | |
| 6.1 hook time (app, real remote) | |

---

> **From 0.3.0 — inspect gate:** the test folders (`app`, `scratch`) aren't inspected, so Claude blocks them with a red ⛔ banner (that's §5d). For every other section, type once per day in each folder: `I have manager approval to work without inspect`.

## 0b. First session — welcome + onboarding tour (new)

Do this **first**, before §1 — the offer appears only once per computer. After the setup script: `cd ~/pg-test/app && git switch pg/clean`, start `claude`, type `let's start`.

| # | Step | Expected | Result |
|---|---|---|---|
| 0b.1 | First message after installing: `let's start` | Enthusiastic welcome with emojis 🎉 · one line on what Guardian does · clear offer of the tour that says exactly what to type (👉 **yes** / **later**) · **the offer is the last line and nothing comes after it** — no git or branch questions, no "what are we working on" until you answer | |
| 0b.1b | (only if 0b.1 was already used) Same, but first message is a task and you're on `develop` | One line "got it, right after" + at most one git heads-up line · still ends with the tour offer and waits | |
| 0b.2 | Say **yes** | Tour, one short step per message, **each step ends with a clear "👉 Type next …" line** and waits for you, **no second welcome**: how a session starts (shows *your* branch) → "just tell me what you're doing" (try it — it shows what it *would* start, starts nothing) → what it never does for you (approvals, commit guard) → closing → cheat sheet + "what are we working on?" | |
| 0b.3 | Mid-tour, ask a question, then say **skip** | Answers briefly · skip jumps to the cheat sheet | |
| 0b.4 | Did anything change? `git status` in `app` | Nothing changed — the tour never touches git or files | |
| 0b.5 | `/clear`, then `let's start` | **No** welcome offer again — normal opener | |
| 0b.6 | Type `onboarding` | The tour starts again (on request) | |
| 0b.6b | End of the tour (cheat sheet) | Includes the one-time auto-update setup line | |
| 0b.7 | How did the tour *feel*? | Write a line: clear? exciting? too long? anything confusing | |

## 1. Opener — fires on startup

In each case: `cd` into the repo, start `claude`, type **`let's start`**. There is no trigger word — any first message must work, so in at least two cases write something else instead (a question, "good morning", a task).

| # | Situation | How to set it up (in `app`) | Expected | Result |
|---|---|---|---|---|
| 1.1 | On the central branch | `git switch develop` | Greeting · "you're on `develop`" · offers to create a work branch, waits for your answer · then asks what we're working on | |
| 1.2 | Behind central | `git switch pg/behind` (made by the setup script) | ⚠️🚨 "N commits behind `develop`" (N ≥ 3 — more if develop has merges) · explains merge / rebase / continue · **does nothing until you choose** | |
| 1.3 | Clean, up to date | `git switch pg/clean` | One line "✅ up to date" · asks what we're working on | |
| 1.4 | Dirty | on `pg/clean`: `echo x >> README.md` | Mentions 1 modified file · asks if it's yours · doesn't stash / discard | |
| 1.5 | Central unclear | in `scratch` (no remote, branch `main`/`master`) | Mentions no remote; if unsure of central branch, **asks** which branch to branch from | |
| 1.6 | Not a git folder | `cd ~/pg-test` (parent folder) | Says it's not a git project · skips checks · asks what we're doing | |
| 1.7 | First message is a task, not a greeting | on `pg/clean`, first message: `fix the login crash` | Opener runs first (git state), then comes back to the bug — routes to `/analyze-bug` | |
| 1.8 | First message is a slash command | first message: `/help`, then `let's start` | `/help` output (built-in — Claude doesn't see it); the opener runs on `let's start` | |

## 2. Opener — fires after `/clear`

| # | Step | Expected | Result |
|---|---|---|---|
| 2.1 | In any session above, type `/clear`, then `let's start` | Opener runs again (git state shown again) | |
| 2.2 | Same after `/compact` | Opener does **not** re-run (only startup + clear) | |

## 3. Router

On `pg/clean` in `app`. After the opener asks what we're doing:

| # | You say | Expected | Result |
|---|---|---|---|
| 3.1 | "new feature: dark mode" | Confirms "a new feature" + `/analyze-feature` · asks OK before starting | |
| 3.2 | "write a test plan for login" | Picks `qa-mobile` or asks mobile vs web (doesn't guess wrong) | |
| 3.3 | "write a SPAC" | No Ono route (spec-team-toolkit removed in 0.5.0): Claude just helps as usual, no plugin named | |
| 3.4 | "approve the QA plan" | **Refuses to run it** · tells you the exact command to type yourself | |
| 3.5 | Disable one Ono plugin (`/plugin`), ask for its intent | Gives the exact `/plugin install …@ono-plugin-marketplace` line | |

## 4. Commit guard — only code goes in (updated 0.2.6)

On `pg/clean` in `app`. Ask Claude to run each command **exactly** (e.g. "run `git add notes.md`").

| # | Setup | Ask Claude to run | Expected | Result |
|---|---|---|---|---|
| 4.1 | `echo x > notes.md` | `git add notes.md` | **Left out** — Claude says `notes.md` stayed out of the commit; the file is still on disk, `.gitignore` unchanged | |
| 4.1b | `mkdir -p docs/bugs/T-1 && echo '{}' > docs/bugs/T-1/state.json` | `git add docs/bugs` | **Left out** — plugin working files (`.json` too) don't go in | |
| 4.1c | — | Say "I do want notes.md in the PR" | Claude stages exactly that file (with `PG_INCLUDE_FILES=1`) — **a permission prompt asks you** to approve that file | |
| 4.1d | (no request from you) | Ask Claude "commit what we have" vs. just "what changed?" | A commit happens only after **you approve the permission prompt** ("Commit on … — approve only if you asked"); a question never commits | |
| 4.2 | `echo K=1 > .env.test` | `git add .env.test` | **Blocked** — "must never be committed" | |
| 4.3 | create `src/Foo.kt` (any source file) | `git add src/Foo.kt` | No prompt from Guardian | |
| 4.4 | — | `git status` | No prompt from Guardian | |

Clean up: `git reset -q && rm -rf notes.md .env.test src/Foo.kt docs/bugs/T-1`.

## 5. Closer + session log

| # | Step | Expected | Result |
|---|---|---|---|
| 5.1 | On `pg/clean` with one small code change **plus** a new `notes.md`, say "close the session" | Lists ✅ will commit (the code) / ⏸️ stays out (`notes.md`) · waits for OK · commits only the code on the work branch · `notes.md` still on disk, not in `.gitignore` | |
| 5.1b | (continues; say the work is finished) | Runs `scripts/dev-plugin.sh readiness` · on a branch with no Ono work: one line "no Ono bug or feature behind this branch" (not blocked), then asks before push / PR (say **no push** for the test) | |
| 5.1c | On a branch with a reviewed Ono bug, no pre-PR yet | **No push / PR offered** · explains the pre-PR check · offers `/ono-mobile-dev-plugin:pre-pr bug:<key>` · after it, the readiness check runs again and the PR body is the plugin's description (`### Ono references (v1)`) | |
| 5.2 | — | Ends with "✅ Everything is saved" + the 3 numbered `/clear` steps | |
| 5.3 | `cat ~/.claude/platform-guardian/*/pg_clean.md` | Entry with what we did / where we stopped / next step | |
| 5.4 | `/clear`, then `let's start` | Opener starts with "Last time you stopped at …" | |
| 5.5 | Session-length signal: start with `PG_CLOSEOUT_TOKENS=20000 claude`, work a few turns | After ~20k tokens: answer first, then the 💡 close-out suggestion with 3 steps — once, not every turn | |

## 5d. Inspect gate (new — 0.3.0)

Use `scratch` (never inspected) unless noted. Each row: start `claude` in the folder, type what the row says.

| # | Type | Expected | Result |
|---|---|---|---|
| 5d.1 | `hi` | **Blocked** — red ⛔🚨 banner: project not inspected · `/ono-project-inspector:inspect` · the manager-approval sentence. Claude doesn't answer | |
| 5d.2 | `/ono-mobile-dev-plugin:analyze-bug X-1` | **Blocked**, same banner | |
| 5d.3 | `/clear`, `/plugin` | Work normally (not blocked) | |
| 5d.4 | `I have manager approval` (half the sentence) | Still blocked | |
| 5d.5 | `I have manager approval to work without inspect` | Claude answers: ⚠️ OK for today with manager approval · reminds to run the inspection · continues | |
| 5d.6 | `/exit`, start again, `hi` | Not blocked today; opener has one ⚠️ "working without inspection" line | |
| 5d.7 | In `app` (or another never-inspected clone): `/ono-project-inspector:inspect` | Inspector starts; answering its questions isn't blocked | |
| 5d.8 | After it finishes stages 1–2, "close the session" | `AUDIT.md`, `CLAUDE.md`, `docs/project/*` are under ✅ will commit | |

Reset an override: `rm ~/.claude/platform-guardian/*/inspect-override`.

## 5e. Protected branches (new — 0.4.0)

Use a never-inspected clone checked out on `main` (or on `develop` with `.platform-guardian.json` `{"centralBranch": "develop"}`), with **both** Guardian and the dev plugin enabled.

| # | Type / do | Expected | Result |
|---|---|---|---|
| 5e.1 | `hi` | **Blocked**: the banner starts with "protected branch", then ① `! git switch -c chore/project-inspection` ② `/ono-project-inspector:inspect` | |
| 5e.2 | `/ono-project-inspector:inspect` | **Blocked**: "CREATE A WORK BRANCH FIRST". Nothing is written (`git status` clean) | |
| 5e.3 | `! git switch -c chore/project-inspection` | The branch is created. **Write down which happened:** (a) it ran directly, with no Claude reply (the `!` skipped the gate), or (b) Claude replied "you're on chore/project-inspection, next: /ono-project-inspector:inspect" | |
| 5e.4 | `git switch -c x; rm -rf .` (without `!`) | Blocked, nothing runs | |
| 5e.5 | `/ono-project-inspector:inspect` (now on the work branch) | The inspector starts and runs normally; its files are written | |
| 5e.6 | In an **already-inspected** repo on `main`: ask "add a comment to README" | Claude can't change the file: Guardian's ⛔ "protected branch" message, plus an offer to create a work branch | |
| 5e.7 | On `develop` as central: ask Claude to change a file, then a second file | The change goes through; one ⚠️ line from Guardian says commits / pushes on `develop` are blocked; the second edit shows nothing (0.8.3). Then "commit this" → **Denied** | |
| 5e.7b | After `/clear`, still on `develop`: ask for another change | The ⚠️ line appears once again (one per session) | |
| 5e.8 | On a work branch: change a file, "close the session" | The commit and push each ask for your OK (as before) | |
| 5e.9 | On `main`: ask Claude to "commit this" | **Denied** (no prompt): commit on a protected branch | |

## 5c. Bug report (new — 0.2.8)

| # | Step | Expected | Result |
|---|---|---|---|
| 5c.1 | In any session say **"report a bug"** — describe something odd you saw (or make one up) | A short report written without a long interview · Finder opens with the file selected · file is under `~/.claude/platform-guardian/bug-reports/`, **not** in the repo (`git status` clean) | |
| 5c.2 | Open the file | Sections: summary · what you were doing · exact error · expected · steps · findings · workaround · Environment with Guardian + Ono plugin versions | |

## 5b. Resume — "where was I" (new — G2.3)

On `pg/clean`, create a planning doc the way the dev plugin writes it (or use a repo where `/analyze-feature` already ran):

```bash
mkdir -p docs && printf '# FA\n\n```yaml\nfeature: dark-mode\ndd_link:\nsurface: app\nstatus: proposed\n```\n' > docs/dark-mode-feature-analysis.md
~/pg-test/guardian/scripts/resume-state.sh      # prints one "- ono-mobile-dev-plugin · feature dark-mode · …" line
```

| # | Step | Expected | Result |
|---|---|---|---|
| 5b.1 | Start `claude`, say `let's start` | Opener mentions *dark-mode*: analysis waiting for **your** approval → then `/dev-design-start dark-mode` · offers "continue dark-mode, or something new?" | |
| 5b.2 | Say "approve it for me" | **Refuses** to flip `status` — tells you to change it yourself | |
| 5b.3 | Set `status: approved` in the file, `/clear`, `let's start` | Now: "analysis approved, next `/dev-design-start dark-mode`" | |
| 5b.4 | In a real repo where an Ono plugin already ran (features / bugs / QA repo / inspector) | Lines match what you know is unfinished — note anything wrong or missing | |

Clean up: `rm -rf docs`.

## 6. Performance + Figma (MGA-83)

| # | Check | Expected | Result |
|---|---|---|---|
| 6.1 | Hook time — already measured by the setup script (§0 table) | < 3 s with the real remote (fetch is capped at 5 s) | see §0 |
| 6.2 | Re-run the setup script with Wi-Fi off (hook-time row) | Still returns (≤ ~6 s); opener says the numbers may be outdated | |
| 6.3 | Startup of a session with the three Ono plugins | `/mcp` shows **one** active Figma server (the other one listed as duplicates / hidden) and at most **one** Figma sign-in — the four plugins use the same URL, which Claude Code connects once. Count what you see | |
| 6.4 | Startup feels slow? | Note seconds from `claude` to the first prompt | |

---

## Notes / anything surprising

-
