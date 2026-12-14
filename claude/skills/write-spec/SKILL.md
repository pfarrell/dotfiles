---
name: write-spec
description: Use when writing a GitHub issue or Jira work item (including fugue's new-issue "i" conversation), or any spec meant to be implemented by an agent without a human watching. Shapes the issue as a spec with executable acceptance checks, scope limits and stop conditions, and saves it to Recall.
---

# Write a spec an agent can implement unattended

The issue IS the spec. A headless run (`fugue run`) will implement it with no one watching, and the user reviews only at two points: this conversation, and the PR. Everything the implementer needs to know when to stop, and how to prove it's done, must be in the text.

## Conversation

1. `git fetch` and read the relevant code on `origin/main` (not the local checkout). Record the short sha.
2. Ask focused questions one at a time. Push for:
   - the **simplest approach** that meets the goal, reusing existing patterns/components;
   - what is **out of scope**;
   - how each requirement can be **checked by a command** (test, curl, read-only SQL, screenshot, golden image).
3. If a requirement can't be checked mechanically, say so and ask whether to drop it, narrow it, or mark it "verify at PR review".
4. Do not modify repo files. Do not write an implementation plan or task list. That belongs to the implementer.

## Saving

When the user agrees with the wording:

1. `recall folio create "<Title>"`. Note the folio URL.
2. Write the draft (to fugue's draft path if one was given; else a temp file): title on line 1, blank line, body. Put `Recall folio: <url>` as the body's last line so the implementer pushes its plan to the same folio.
3. `recall push <draft> --folio <folio-id> --title "<Title>" --type note --tags design`. **No `--json`** (fugue parses the `Saved:` line). Share the URL.
4. In fugue: tell the user to `/exit`, and fugue files the issue. Outside fugue: `gh issue create --repo <owner/repo> --title ... --body-file <draft>` for pfarrell repos; for Civis repos, `acli jira workitem create --project <KEY> --type Task --summary ... --description ...`. Ask before creating.
5. Revisions: rewrite the same draft file and `recall push --id <item-id> ...` (update in place, never a fresh push).

## Template

GitHub: Markdown as below. **Jira: plain text** with no Markdown. Use CAPITALIZED section labels, "- " bullets, and numbered lines instead of the table.

```markdown
<Title: imperative, specific>

**Base:** origin/main @ <sha>  ·  **Delivery:** PR only, no merge, no deploy

## Goal
One or two sentences: the user-visible outcome and why.

## Current behavior
What happens today, with path:line references checked on main.

## Desired behavior
- When <X>, then <Y>.   (one testable behavior per bullet)

## Approach
The simplest design that works, in a few bullets. Name the existing patterns to reuse.

## Out of scope
- Tempting adjacent work the implementer must not do (refactors, renames, upgrades, new settings).

## Acceptance checks
The implementer runs every check and pastes the evidence in the PR.

| # | Check | Command | Expected evidence |
|---|-------|---------|-------------------|
| 1 | New behavior covered by tests | `<cmd>` | passing output naming the new tests |
| 2 | Typecheck, lint, full suite, build | `<cmd>` | clean |
| 3 | Live/visual check (UI/rendering changes) | `<playwright / golden render / preview>` | screenshots at 390x844 and 1440x900, or image diff |
| 4 | <feature-specific> | `<curl / read-only SQL / log grep>` | <value or line> |

## Stop conditions
Stop, comment on this issue explaining why, and don't improvise if:
- an assumption in "Current behavior" is false on main;
- the work needs a migration, new dependency, production write, or deploy not listed here;
- any acceptance check still fails after 3 debugging attempts;
- <feature-specific tripwire>.

## Deliverable
A branch and PR with: what changed, each acceptance check with its evidence, anything unverified, and follow-ups noticed but not done.

Recall folio: <url>
```

## Quality bar before saving

- Every "Desired behavior" bullet maps to at least one acceptance check.
- No check says "works correctly" or "looks good". Each names a command and expected output.
- Out of scope has at least one entry.
- Stop conditions include at least one tripwire specific to this change.
