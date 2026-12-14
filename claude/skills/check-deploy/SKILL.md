---
name: check-deploy
description: Use when the user asks whether a change or commit is live/deployed, or before claiming a feature "isn't deployed yet" or "should now be live" in an SSH+rsync-deployed project. Also use when setting up deploy-status tracking in a new project.
---

# Check Deploy Status

Reports whether the code running on a remote host matches the commits sitting
locally, per deploy layer (e.g. frontend/backend). Replaces manually SSHing
in and comparing file mtimes or release-directory timestamps against `git
log` — run the command and read its output instead of inferring.

## Using it in an already-configured project

```bash
npm run deploy:status
```

Run this from anywhere inside the project (it walks up from the current
directory to find `deploy-check.config.json`). Output is one line per
configured layer:

```
frontend  deployed 3a9f21c (2026-07-14 18:02, clean)   HEAD 3a9f21c   ✅ up to date
backend   deployed 9c1e004 (2026-07-13 09:11, clean)   HEAD 3a9f21c   ⚠️  3 commits behind
            9c1e004..3a9f21c (server):
            3a9f21c feat: show track/album counts in playlists
            d716f34 feat: hide redundant artist name on artist's own album cards
            3ea8984 feat: add track counts to playlists
```

Before telling the user whether a change is live, or before deciding a bug
report implies broken code rather than an undeployed fix, run this and read
the actual per-layer status — don't guess from `git log` alone.

**A layer showing "up to date" despite differing SHAs** means the deployed
commit is stale but nothing under that layer's `sourcePaths` has changed
since — not a bug, just scope-aware drift detection.

**"DIRTY BUILD"** next to a deployed stamp means that build was produced from
a working tree with uncommitted changes — an exact SHA match can't be fully
trusted; say so if it's relevant to what the user asked.

**"not stamped yet"** means the layer predates this tooling, or the config
was just added and nothing has redeployed since — deploy once to populate it.

## Setting this up in a new project

This tool is shared — nothing project-specific lives outside
`~/.claude/skills/check-deploy/`. A new project needs three small additions:

1. **`deploy-check.config.json`** at the project root, one entry per deploy
   layer:
   ```json
   {
     "layers": [
       {
         "name": "<layer-name>",
         "remoteHost": "<host>",
         "remotePort": <port>,
         "remoteUser": "<user>",
         "remotePath": "<absolute path to the directory deploy.sh rsyncs this layer's build output into>",
         "sourcePaths": ["<repo-relative paths whose commits should count as touching this layer>"]
       }
     ]
   }
   ```

2. **A stamping step added to the layer's build script**, so the commit SHA
   travels with the build output that already gets rsynced — no changes to
   the deploy script itself:
   ```json
   "build": "<existing build command> && node ~/.claude/skills/check-deploy/stamp-version.cjs <build-output-dir>/version.json"
   ```

3. **A `deploy:status` script**:
   ```json
   "deploy:status": "node ~/.claude/skills/check-deploy/check-deploy.cjs"
   ```

After the next deploy of a given layer, its `version.json` will exist on the
remote and `deploy:status` will report real drift instead of "not stamped
yet".

## Requirements

Only works for SSH+rsync-style deploys where the build output directory
(the thing `deploy.sh` rsyncs) is a real filesystem location on the remote
host reachable over SSH with key-based auth (no password prompt) — the same
access `deploy.sh` itself already relies on.
