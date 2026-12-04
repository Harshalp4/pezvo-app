# PEZVO Execution Control Center

Internal execution tracker for PEZVO. Three logins, no roles, no permissions — identity
exists so a note has an author and a change has a name against it.

Standalone. Shares nothing with `Pezvo.API`.

## Run it

```bash
npm install
npm run seed     # creates the SQLite file, applies migrations, loads the task list
npm run dev      # http://localhost:3000
```

Logins are seeded from `scripts/seed.ts`. Set the password with `SEED_PASSWORD`:

```bash
SEED_PASSWORD="a-real-password" npm run seed
```

Without it, a local database falls back to `pezvo-change-me`; a remote database refuses to
seed. Change it before this goes anywhere real.

## The task list lives in YAML

`seed/*.yaml`, one file per phase. Edit them in any text editor, no app required.

`npm run seed` is safe to re-run. Content (title, description, phase, ordering) is owned by
the YAML and rewritten every time. State (status, priority, owner, dates, notes) belongs to
whoever is using the app and is only ever set when a row is first created — so the task list
can keep being refined for months while the app is live, and nobody's progress is reset.

Tasks added from inside the app have no `seedKey` and are never touched by seeding.

## Data

SQLite. Local dev is a plain file at `data/ecc.db`; the same `@libsql/client` points at
Turso in production by changing `DATABASE_URL` to the `libsql://` URL and adding
`DATABASE_AUTH_TOKEN`. No code change.

Tables: `users`, `phases`, `tasks` (a subtask is a task with a `parentId`), `notes`,
`activity`.

## Scripts

| | |
|---|---|
| `npm run dev` | development server |
| `npm run seed` | migrate + load/refresh the YAML task list |
| `npm run db:generate` | regenerate migrations after editing `src/db/schema.ts` |
| `npm run typecheck` | `tsc --noEmit` |
| `npm run build` | production build |
