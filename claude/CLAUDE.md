# Global working preferences

These apply across all projects, on top of whatever the current repo's own CLAUDE.md says (project-specific instructions win on conflict).

## Testing & deployment discipline

Before committing or deploying, run the project's typecheck, lint, and full test suite (whatever they're called in that repo's `package.json`/`Makefile`/equivalent) and confirm all three are clean. Verify the project actually builds locally before pushing or deploying — don't rely on CI or a remote deploy step to catch a build failure for the first time.

## Node version management

Most current projects are Next.js/TypeScript, managed with `nvm`. New Node-based projects should get a `.nvmrc` pinning the Node version in active use, so `nvm use` picks the right one without guessing — this avoids drifting across the many Node versions (`v20.x`–`v24.x`) that tend to accumulate on this machine over time. This doesn't apply to non-Node projects (Rust, C, C++).

## Mobile / PWA UI changes

When touching mobile CSS or layout on a PWA project, check whether the change regresses a prior *deliberate* sizing/layout commit (header/footer dimensions, safe-area insets, horizontal scroll) before considering the fix complete — re-check `git log` on the touched files if the change is nontrivial. Verify `box-sizing` assumptions rather than assuming a fix is complete after it looks right in one viewport.

## Starting fugue work
When I ask you to start work on a repo, run
`fugue start --detach <repo> [--ticket KEY] --slug <slug> [--prompt '<first prompt>']`
and tell me every line it prints. Never run `fugue start` without `--detach`.


## Model choice

Prefer Sonnet for implementation work, including subagents and unattended runs. Choose Opus when the effort or the decisions warrant it: ambiguous specs, cross-cutting design choices, tricky concurrency or data-safety logic, or after Sonnet has failed at a task. Say which model was used and why when it isn't Sonnet.

## Docs & context

- Specs, plans, reports and design notes go to Recall (recall-cli skill), never local `docs/` files or claude.ai artifacts.
- Before designing or planning, `git fetch` and read the relevant code on `origin/main`. Don't reason about existing behavior from a stale worktree or memory. If main moved since a spec was written, say so before implementing.
- Issues and specs for fugue projects are written with the `write-spec` skill.

## Scope discipline

- Propose the simplest design that meets the goal first. If something heavier seems needed, still give the simple option, plus what it fails at.
- When diagnosing, rule out cheap causes (config, restart, network, stale build/cache, wrong checkout) before blaming hardware, drivers or architecture.
- Do only what the spec asks. Note adjacent improvements in the final report; don't build them.

## Definition of done

Done means the acceptance checks pass and you've shown the output, not that the code looks right.
- Run typecheck, lint, full test suite and build.
- UI/rendering changes also need a live check (screenshots at phone and desktop size, golden image, or the real device), and you must look at the result.
- End with a report: what changed, each check with its evidence, and anything unverified, listed explicitly.

## Unattended runs (no human watching)

Humans review at two points: the spec, and the PR merge. Everything between runs without supervision.
- Work in a fugue worktree off latest main. Copy `.env.local` from the main checkout if it's missing.
- Committing and pushing the branch and opening a PR is allowed. Never merge, deploy, or write to production data. This overrides per-project "don't commit" rules for unattended runs only. Those rules still apply in attended sessions.
- If a spec assumption is false or the approach must materially change, stop and comment on the issue. Don't improvise.
- Retry a failing check at most 3 times with systematic debugging, then stop and report.
- When telling me to run something, name the directory (worktree vs main checkout).

## Infrastructure

- Prod server (all projects): `ssh -p 10022 172.16.1.10` on the LAN; `patf.com` port 10022 may work from outside.
- Jukebox Pi: `172.16.1.115`. Network trouble: check router restart and which SSID it joined before suspecting hardware; confirm physical setup (e.g. Ethernet) before proposing it.
- Production DB: read-only, `LIMIT`ed queries. Check indexes before heavy queries. Show SQL before running. Writes/destructive scripts: dry run first, and get my OK.
- `pkill -f` patterns must not match your own shell: use `pkill -f '[k]iosk'`.
