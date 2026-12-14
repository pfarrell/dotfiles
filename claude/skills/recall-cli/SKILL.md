---
name: recall-cli
description: Use when the user asks to save, push, or send a file or document to Recall, wants to search or retrieve something from Recall, or immediately after a design spec or implementation plan is written.
---

# Recall CLI

Personal knowledge store CLI, installed at a path on `$PATH` (commonly `~/.local/bin/recall`). Run `recall version` if unsure it's installed.

## Auth

```bash
recall auth                # opens a browser to authorize this machine; saves a token to ~/.config/recall/config.json
recall auth --no-browser   # headless/SSH: prints a link to open on any device, then reads back the callback address
```

Run this once per machine before using any other command. With `--no-browser`, open the printed link elsewhere, authorize, then paste the `http://127.0.0.1:.../callback?...` address the browser lands on (it won't load) into the terminal within 10 minutes.

```bash
recall auth status          # exit 0 when signed in, non-zero when not (no browser)
recall auth status --json   # {"signedIn":true,"username":"...","server":"..."}
```

`auth status` makes one request to the server, so an expired or revoked token reports "not signed in" (exit 1), as does a missing token. If the server is unreachable it also exits non-zero, with a different message.

## Tasks

```bash
recall task list [--tag work] [--json]     # open tasks: yours plus ones assigned to you
recall task add --title "..." [--description "..."] [--due YYYY-MM-DD] [--tags a,b] [--json]
recall task edit <id|url> [--title "..."] [--description "..."] [--due YYYY-MM-DD | --no-due] [--json]
recall task done <id|url> [--json]
recall task reopen <id|url> [--json]
recall task rm <id|url> [--json]           # delete
```

- `task edit` only changes the fields you pass. `--description ""` clears the description; `--no-due` clears the due date. With no change flags it errors (`nothing to change`).
- `task done`/`reopen`/`edit`/`rm` refuse an ID that is not a task (e.g. a reminder) without changing anything.
- `task done` on an already-done task (and `reopen` on an open one) succeeds without doing anything, so retries are safe.
- Marking a task generated from a recurring reminder done moves the reminder to its next date and creates the next task, exactly as in the web UI. Reopening undoes that; a task whose bounded recurrence has finished cannot be reopened (error).
- Only the owner can reopen, retitle, re-describe, re-date or delete a task; an assignee can only mark it done.

## Reminders

```bash
recall reminder list [--json]          # all active reminders, soonest next occurrence first
recall reminder done <id|url> [--json] # recurring reminders move to their next date
```

Creating and editing reminders (repeat interval, yearly dates) is done in the recall web app, not the CLI. A recurring reminder also has an open generated task, so it shows up in both `reminder list` and `task list`; the two are linked by `openTaskId` (on the reminder) and `sourceReminderId` (on the task). Marking either done lands on the same next date.

## JSON output (`--json`)

Every task/reminder command (and `auth status`) accepts `--json`. List commands print an array (`[]` when empty), single-item commands print one object, `task rm --json` prints `{"id":"...","deleted":true}`. Item shape:

```json
{
  "id": "uuid",
  "type": "task",
  "title": "Buy cable",
  "description": "USB-C",
  "dueDate": "2026-11-05",
  "nextOccurrence": null,
  "status": "open",
  "tags": ["work"],
  "url": "https://patf.com/recall/items/<id>",
  "origin": "mine",
  "sourceReminderId": null
}
```

- `type` is `task` or `reminder`. `description` and `dueDate` are `null` when unset (`dueDate` is always `null` for yearly reminders).
- `nextOccurrence` (`YYYY-MM-DD`) is set for reminders and `null` for tasks. Reminder `status` is always `open`.
- Tasks also carry `origin` (`mine`, `assigned` or `delegated`) and `sourceReminderId`; reminders carry `openTaskId` instead. `origin` is only known for `task list` (and `task add`, which is always `mine`); other single-task commands print `"origin": null`.
- Errors never produce JSON: a short message goes to stderr and the exit code is 1.

## Push (save to Recall)

```bash
recall push <path> --title "..." --tags "tag1,tag2" --type note
# or pipe content in:
cat notes.md | recall push --title "..." --type note
```

- `--type` — one of `code`, `chat`, `media`, `recipe`, `link`, `note`, `reminder`, `secret`, `task`, `tab` (default: `note`). Do not use `writing` — it no longer exists; use `note` instead.
- `--tags` — comma-separated, optional.
- `--add-to` — interactively connect the pushed item to an existing item or folio. Interactive only: it can't be combined with `--folio` or `--json`.
- `--folio <id|url>` — put the pushed item into that folio without prompting. If an item with the same title and type is already in that folio, it is updated in place instead of duplicated, so retries and revisions are safe. Account-wide title grouping is skipped.
- `--json` — print the result as JSON instead of the `Saved:` line. Can't be combined with `--add-to` or a URL capture.

Returns: `Saved: <uuid> (<type>) "<title>"`

With `--json`: `{"item":{"id","type","title","url"},"folio":{"id","url"}|null,"status"}`. `status` is `created`, `updated` (in-place update, including `--id`/`--slug` and in-folio title matches), `unchanged`, or `appended` (account-wide title grouping without `--folio`). `folio` is `null` when the item isn't in a folio. Failures go to stderr with a non-zero exit.

## Updating an existing item (update-in-place)

```bash
recall push --id <uuid> --title "..." --tags "tag1,tag2" <file>
recall push --slug <slug> --title "..." <file>
# or pipe content in:
cat notes.md | recall push --id <uuid>
```

- `--id` (accepts a raw UUID or a full item URL) or `--slug` targets an existing item and overwrites its title/content/tags (or replaces the file, for binary pushes) in place via `PATCH /api/items/{id}`. No new item is created. Add `--folio <id|url>` to also add the item to that folio (it is added first, then overwritten).
- Use this — not a fresh `push` — whenever you're revising something already in Recall (a spec, a plan, notes) rather than capturing something new. Get the target ID/slug from the original push's `Saved: ...` output or from `recall search`.
- Plain `recall push` (no `--id`/`--slug`) always creates a new item; `--new` always creates a new item, never overwriting an existing one with the same title (except with `--folio`, which matches by title and type within the folio). `--id`/`--slug` is the only way to edit an existing item's content instead of creating a sibling.

## Design specs & implementation plans

Push design docs and implementation plans to Recall immediately after writing them — don't wait to be asked. Do NOT commit these files to git (e.g. `docs/superpowers/specs/`, `docs/superpowers/plans/`) — Recall is the archive, not the repo.

```bash
recall push --title "Feature Name" --type note --tags "design" path/to/spec.md
recall push --title "Feature Name" --type note --tags "implementation" path/to/plan.md
```

- Use the SAME `--title` for the spec and its plan. Notes support an optional title: untitled notes are tweet-like quick captures, titled notes behave like every other type — including title-match folio grouping. Matching titles across pushes auto-group the spec and plan into one folio.
- **Tag by document type, not the pair as a whole**: the design spec gets `design`, the implementation plan gets `implementation` — never tag a plan `design`. No other extras like `recall`, `cli`, or topic-specific tags on either.
- **Revising a spec or plan after further discussion**: update the existing item in place — `recall push --id <uuid> --title "Feature Name" --tags "design" path/to/spec.md` (same title/tag, same ID) — rather than pushing it fresh. A plain re-push creates a second item that just gets grouped into the same folio by title match, leaving the superseded version sitting alongside the current one.
- After each push, share the returned Recall URL with the user for review.

## Folios

```bash
recall folio create "<title>" [--description "..."] [--json]
recall folio add <folio-id|url> <item-id|url>... [--json]
```

- `folio create` prints `Folio: <url> "<title>"`; with `--json`, `{"id","title","url"}`.
- `folio add` prints an `Added: ...` or `Already in folio: ...` line per item, then `Folio: <url>`. Items already in the folio are reported, not errors. With `--json`: `{"folio":{"id","url"},"items":[{"id","added"}]}`.
- Partial failure: a bad item prints `Failed: <url>: ...` to stderr and the command keeps going. Items that did succeed are still printed on stdout (text or JSON), then the command exits non-zero (`N of M items could not be added`). A non-zero exit does not mean nothing was added.
- A missing or non-editable folio, or an auth failure, aborts before any further items are tried. If nothing had been added, stdout is empty (no JSON). Scripts should check the exit code before parsing stdout.
- `recall folio list [--json]` lists your folios (status, item count, title, URL); `--json` gives `[{"id","title","url","itemCount","status","updatedAt"}]`, `status` being `in_progress`, `done` or `null`. To search folios by title, call the server API: `GET /api/folios?q=<text>`.

### Scripted session folio

To collect everything from one script or agent session in a folio:

```bash
FOLIO=$(recall folio create "Session title" --json | jq -r .id)   # create once, keep the id
ITEM=$(recall push --folio "$FOLIO" --title "Spec" --type note --tags design --json spec.md | jq -r .item.id)
recall push --folio "$FOLIO" --title "Spec" --type note --tags design spec.md   # same title: revises in place
recall push --id <item-id> --folio "$FOLIO" --title "Other" other.md            # add an existing item, then overwrite it
```

In-folio matching is by same title AND same type.

### Folio work: status, summaries, finalize

A folio can hold one unit of agent work. Mark it in progress while artifacts arrive, write the three summaries, and finalize it when the work is complete:

```bash
recall folio set <folio> --in-progress                       # ordinary folio -> in progress
recall folio set <folio> --overview @summary.md              # agent summary (markdown)
recall folio set <folio> --work-summary - < done.md          # what was produced/changed (markdown)
recall folio set <folio> --decisions @decisions.json         # JSON array of decisions
recall folio finalize <folio> [--overview V] [--work-summary V] [--decisions V]
recall folio show <folio> [--json] [--content]
```

- `<folio>` is an id or a folio URL. `V` is literal text, `@path` (read a file) or `-` (stdin; only one flag per command may use `-`).
- `set` needs at least one flag. Writing any summary to an ordinary folio also marks it in progress. `--decisions` must be a JSON array of `{"text","itemId"?,"anchor"?}`; invalid JSON fails before anything is sent.
- `finalize` marks the work `done` (all flags optional) and can be run again; adding items to a done folio doesn't change its status.
- `set` / `finalize` print `Folio: <url> (<status>)`; with `--json`, `{"id","url","status"}`.
- **Precedence:** the three summaries (`overview`, `workSummary`, `decisions`) each have an agent version and a recall version. What you write is the agent version and is always shown when present; recall never overwrites it. For any summary the agent didn't write, recall generates one from the folio's documents and code: a few minutes after `finalize`, and while in progress once the folio has been quiet for ~10 minutes (checked every 15 minutes).
- **Citations:** a decision can cite the item it came from (`itemId`) and a section in it (`anchor`). Anchors are `item-<itemId>` for an item and `item-<itemId>-<heading-slug>` for an h1–h3 heading in a note; take them from `folio show --json` (`items[].anchor`, `items[].headings[].anchor`). Unknown anchors are shown without a link.
- `folio show` prints title, URL, status, then Summary / What was done / Decisions with `(agent)` or `(recall)`, then the items. `--content` includes each item's full text (never for secrets). Errors go to stderr with a non-zero exit and nothing on stdout.

`folio show --json` prints the server's folio object unchanged:

```json
{ "id": "...", "title": "...", "url": "https://.../recall/folios/<id>",
  "status": "in_progress | done | null", "finalizedAt": "ISO | null",
  "digests": {
    "overview":    { "agent": "markdown | null", "recall": "markdown | null", "shown": "agent | recall | null" },
    "workSummary": { "agent": "...", "recall": "...", "shown": "..." },
    "decisions":   { "agent": [{ "text": "...", "itemId": "...", "anchor": "..." }] , "recall": [ ... ], "shown": "..." } },
  "items": [{ "id", "title", "type", "createdAt", "addedAt", "tags", "summary", "url", "anchor",
              "headings": [{ "depth", "text", "anchor" }], "content": "only with --content" }] }
```

Items are listed oldest-added first. A typical agent run:

```bash
FOLIO=$(recall folio create "Unit of work" --json | jq -r .id)
recall folio set "$FOLIO" --in-progress
recall push --folio "$FOLIO" --title "Spec" --type note --tags design spec.md
# ...more artifacts...
recall folio finalize "$FOLIO" --overview @overview.md --decisions - < decisions.json
recall folio show "$FOLIO" --json | jq .digests
```

## Search

```bash
recall search   # interactive TUI search (bubbletea); enter opens the item in a browser, d deletes
recall search "query" [--tag work] [--limit N] --json   # print results and exit (no TUI)
recall search [--limit N] --json                        # no query: most recent items
```

`--json` prints an array, best match first (`[]` when nothing matches):

```json
[{"id":"...","title":"...","type":"note","summary":"...","tags":["..."],
  "createdAt":"2026-10-19T12:00:00Z","confidence":0.42,"url":"https://.../items/...",
  "folios":[{"id":"...","title":"...","url":"https://.../folios/..."}]}]
```

- `confidence` is recall's own relevance score (higher is better). It ranks results within one search and is not comparable to other tools' scores; it is `null` when there is no query.
- `folios` lists the folios the item is in (ones you own or that are shared with you); `[]` when none, and always `[]` when there is no query.
- `summary` is `null` when the item has none. Full item content is not included; use `recall cat <id>`.
- `--limit` defaults to the server's (20 for a search, 50 for recent items). `--tag` requires a query.
- On any failure (not signed in, server unreachable or erroring) nothing goes to stdout and the exit code is non-zero.

## Pull / cat (retrieve an item)

```bash
recall pull <id>   # download an item's file/content to the current directory
recall cat <id>    # print an item's content to stdout
```

## Tag

```bash
recall tag <id|url> <tag>...   # add one or more tags to an existing item
```

## Secret (vault)

```bash
recall secret list       # list vault items
recall secret read <id>  # read a specific secret
recall secret add        # add a new secret
```

## Backups

Backup sets catalog large backup files (up to ~500 MB, streamed, never held in memory) with per-set retention counted in generations. Policies: `rolling`, `rolling_long_term`, `manual`. All commands accept `--json`.

```bash
recall backup push "bemused prod DB" /var/backups/db.sql.gz   # upload; verifies the SHA-256, prints pruned generations
recall backup register "bemused prod DB" /mnt/nas/db.sql.gz   # file already on the server (path as the server sees it)
recall backup list                                            # all sets: policy, count, total size, latest
recall backup list "bemused prod DB"                          # generations of one set
recall backup pull "bemused prod DB" [seq] --output db.gz     # newest by default; SHA-256 verified; --force to overwrite
recall backup policy "bemused prod DB" --policy rolling_long_term --keep 7 --long-term-every 4 --long-term-cap 12
recall backup delete "bemused prod DB" --yes                  # delete the set, every generation (pinned too) and their files
```

`policy` does a dry run first; if it would delete generations it exits 1 until re-run with `--yes`. `delete` without `--yes` only reports what it would delete and exits 1. If some files can't be deleted, `delete` keeps those generations and the set, prints a warning for each, and exits 1. Re-running retries them. Pushing to a deleted set's name starts a new set at #1.

Cron one-liner (daily at 02:30):

```bash
30 2 * * * /usr/local/bin/recall backup push "bemused prod DB" /var/backups/db.sql.gz
```

## Self-management

```bash
recall version          # print the installed CLI version
recall update            # install a newer CLI binary, then refresh this skill file if installed
recall update --check    # check only, don't install or refresh anything
recall skill install     # install or refresh this skill file from the server
recall uninstall          # remove the recall binary
```

## Common tags

- `design` — design specs specifically; see "Design specs & implementation plans" above for the full workflow.
- `implementation` — implementation plans specifically (the spec/plan pair share a title but NOT a tag).
