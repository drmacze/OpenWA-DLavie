---
name: Restart fix for NestJS on Replit
description: Why nest start --watch fails to restart after process.exit(0) and how to fix it
---

## Rule
Use `node dist/main` in a while loop instead of `nest start --watch` for the startup script.

**Why:** `nest start --watch` spawns two processes: a TypeScript compiler watcher (parent) and the NestJS app (child). When the NestJS app calls `process.exit(0)` (e.g. after saving config), only the child process exits. The tsc watcher parent stays alive. The while loop in `start-dev.sh` never regains control, so the API stays dead indefinitely — dashboard shows "Restart Failed: Server did not respond after 30 seconds".

**How to apply:** `scripts/start-dev.sh` builds TypeScript once with `npm run build`, then loops on `node dist/main`. When the node process exits, the loop rebuilds (`npm run build`, ~5s) and restarts. Total downtime ~7-10s, well within the dashboard's 30s health check timeout.
