---
name: TypeORM migration setup for PostgreSQL
description: How migrations and data-source.ts are configured for the PostgreSQL data connection
---

## Rule
`src/database/data-source.ts` must only include DATA-layer entities (session, webhook, message, template). Never include auth/audit entities.

**Why:** `ApiKey` and `AuditLog` entities live on the main SQLite connection and use `@Column({ type: 'datetime' })` — a SQLite-only type. Including them in the PostgreSQL data-source causes `DataTypeNotSupportedError: Data type "datetime" in "ApiKey.expiresAt" is not supported by "postgres"`, breaking all TypeORM CLI migration commands.

**How to apply:** In `data-source.ts`, use explicit glob paths for each data module instead of the broad `**/*.entity` glob:
```ts
const dataEntities = [
  __dirname + '/../modules/session/**/*.entity{.ts,.js}',
  __dirname + '/../modules/webhook/**/*.entity{.ts,.js}',
  __dirname + '/../modules/message/**/*.entity{.ts,.js}',
  __dirname + '/../modules/template/**/*.entity{.ts,.js}',
];
```

## Migration state
- `DATABASE_SYNCHRONIZE=false` (env var) → `dataDatabase.synchronize: false` in config → TypeORM uses migrations for PostgreSQL
- `migrationsRun: true` in `app.module.ts` PostgreSQL branch → migrations auto-run on startup
- All 4 existing migrations (`AddMessageStatus`, `AddUuidDefaultsForPostgres`, `AddTemplates`, `AddMessageSessionWaIndex`) are already marked `[X]` in the `migrations` table (were applied when sync=true was active)
- Startup script runs `npm run migration:run:prod` before starting the app as an extra safety net
