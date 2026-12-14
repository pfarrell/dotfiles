---
name: deploy-bemused
description: Use when deploying the bemused project to production at patf.com. There are two independent deployments — frontend and backend — that must be run separately depending on what changed.
---

# Deploying Bemused

## Two Separate Deployments

| What changed | Command | Directory |
|---|---|---|
| React components, CSS, pages | `npm run deploy` | `/home/pfarrell/proj/bemused` |
| Server routes, DB, TypeScript | `npm run deploy` | `/home/pfarrell/proj/bemused/server` |
| Both | Run both commands | Run frontend first |

## Frontend Deploy

```bash
cd /home/pfarrell/proj/bemused
npm run deploy
```

Runs `vite build` then rsyncs `dist/` to `patf.com:/var/www/...` over SSH port 10022.
Live at: `https://patf.com/bemused/app`

## Backend Deploy

```bash
cd /home/pfarrell/proj/bemused/server
npm run deploy
```

Compiles TypeScript → rsyncs to server → `npm ci` → runs any pending migrations → restarts `bemused-api` systemd service.
Live at: `https://patf.com/bemused/api`

## When to Deploy Each

**Frontend only:** changes in `src/`, `public/`, `index.html`, `vite.config.*`

**Backend only:** changes in `server/src/`, `server/migrations/`, `server/package.json`

**Both:** when a feature spans both (new API endpoint + new UI that calls it)

## Database Migrations

Migrations in `server/migrations/` run automatically during backend deploy via `scripts/run-migrations.js`. They are tracked in the `schema_migrations` table and skipped if already applied.

To run a migration manually without a full deploy:
```bash
psql "$BEMUSED_DB" -f server/migrations/NNN_name.sql
psql "$BEMUSED_DB" -c "INSERT INTO schema_migrations (version) VALUES ('NNN_name') ON CONFLICT DO NOTHING;"
```

`BEMUSED_DB` is set in the shell environment and in `server/.env`.
