# OnO Platform Guardian — getting started

One plugin to install. One place to start. The right Ono process every time.

---

## Before you start (1 min)

- In the terminal: `claude --version` → you need **2.1.140 or newer**. Older? Run `claude update`.
- You need access to the **OnOAppsDev** org on GitHub.

## Install (once, 3 min)

1. Open Claude Code anywhere (`claude`).
2. Type these two lines, one at a time:
   ```
   /plugin marketplace add OnOAppsDev/ono-plugin-marketplace
   /plugin install platform-guardian@ono-plugin-marketplace
   ```
3. Turn on automatic updates: `/plugin` → **Marketplaces** → **ono-plugin-marketplace** → **Enable auto-update**.
4. Check: `/plugin` shows **platform-guardian + 6 Ono plugins** that came with it.
5. Quit Claude Code (`/exit`).

## ⛔ First: the project must be inspected

Every Ono project goes through the **Project Inspector** once, before any work. If it hasn't, Claude shows a red ⛔ banner and won't do anything else in that project.

- On `main` / `master` / your project's main branch? The inspector writes files, so it runs on a **work branch**. First type `! git switch -c chore/project-inspection` (any name works; the `!` runs it directly), then run the inspector.
- 👉 Run it: `/ono-project-inspector:inspect` — follow its steps. The results (`AUDIT.md`, `CLAUDE.md`, `docs/project/…`) go into your next PR, so the whole team gets them.
- Already done on `develop` but your branch or commit is older? Not blocked — fine for looking and testing. To change code you want to keep, work on a branch that's up to date with `develop`.
- **Only if your manager approved** working without it for now, type exactly: `I have manager approval to work without inspect` (or in Hebrew: `יש לי אישור מנהל לעבוד בלי inspect`). That opens the project **for today only** — tomorrow it asks again.

## Every day

1. **Go into your project folder** and start Claude:
   ```bash
   cd ~/path/to/your-app
   claude
   ```
2. **Write anything** — "hi", "let's start", whatever. Guardian:
   - checks your git state — which branch you're on, whether you're behind your project's **main branch** (each project has its own — often `develop`; if Guardian isn't sure, it asks you). Something off → you'll see ⚠️🚨 and **you** decide what to do;
   - reminds you where you stopped last time;
   - tells you about PRs teammates asked **you** to review (needs `gh` logged in) — you can pick one as today's work;
   - asks: **bug, feature, QA…?**
3. **Say what you're doing in plain words** — "fix bug ABC-123", "new login screen", "write a QA plan". Guardian starts the right Ono plugin for you. No commands to remember.
4. **Approvals are yours.** When a step needs a human (approving a plan, QA sign-off), Guardian stops and tells you exactly what to type.
5. **Stopping for now** (or Guardian shows 💡 because the session got long) → say **"close the session"**. Guardian saves a note of where you stopped. Your code stays on your computer; if code changed, it asks once whether you want a checkpoint commit — no PR in the middle of the work. Only notes or logs changed? Nothing to commit, no questions.
6. **Bug or feature finished** → say so when you close. Guardian shows what goes into the commit (**your code, plus the plan and review documents the PR needs** — notes and working files stay out unless you ask), asks the dev plugin whether the work is **ready for a PR** (review done, pre-PR check done), then pushes and opens the PR with a ready-made description — never straight to the main branch. **Every commit and push needs your OK** in a Claude Code permission prompt: approve it only if you asked for it. Then type **`/clear`** to start fresh. Nothing is lost.

## Before every PR — the pre-PR check 🔍

When your bug or feature has passed its internal review, the dev plugin runs a quick safety check (`/ono-mobile-dev-plugin:pre-pr`) **before** the PR — usually offered as the next step right after the review, or by Guardian when you close. It looks at the code you changed and everything that uses it, and opens a **one-page PDF** with what to test in the app:

- 🔴 **Must test** — check these before you send the PR.
- 🟠 **Should test** — worth a quick look.
- ⚠️ **Watch out** — spots in the code that look risky.

Test the 🔴 items, then type **push**. Found something broken? Great catch — fix it first, then close again.
The PDF is just for you: it's not saved in the project and never goes into the PR. For Ono work it's required — the PR waits until it's done. You can also ask for it any time: "what could I have broken?"

## Reviewing a teammate's PR 🔎

When someone asks you to review their PR, Guardian shows it when you start a session. Pick it, and the dev plugin reviews it straight from GitHub (or Bitbucket) — **no switching branches**, even with your own changes open. You get only real findings; approving or commenting on the PR stays your call.

## Good to know

- Want a document in the PR? Just say so — "put docs/login-notes.md in the PR". A project that always commits some paths lists them in `.platform-guardian.json`: `"commitPaths": ["docs/specs/**"]`.
- Asked "which branch is the main one?" — Guardian remembers your answer for that project on your computer, so you're asked once (wrong answer? just say "the central branch is …"). To spare your teammates too, add `.platform-guardian.json` to that project with `{"centralBranch": "<its main branch>"}` and commit it — the whole team stops getting asked.
- 🎉 Your **first** session after installing opens with a welcome and a 3-minute tour — say yes.
- 🎓 Type **onboarding** any time to see the tour again.
- Guardian never pushes to the main branch, never updates your branch without asking, never commits secrets.
- On `main`, `master` or your project's main branch, Claude can't change files, commit or push: Guardian blocks it and offers to create a work branch. Your changes go in through a PR.
- In QA repos the QA plugins block Claude from committing — Guardian gives you the commands to run yourself.
- 🐞 **Something broken in the tools** (Guardian, a plugin command, an error that isn't your code)? Say **"report a bug"**. Claude writes an organized report — what happened, the exact error, versions — opens it in Finder, and you send the file to Tom. Claude also offers it by itself when it spots a tool bug.
