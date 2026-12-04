import { createClient } from '@libsql/client';
import { drizzle } from 'drizzle-orm/libsql';
import * as schema from './schema';

/**
 * One client, whether the data lives in a file on this machine or in Turso. Local dev gets
 * `file:./data/ecc.db`; production sets DATABASE_URL to the libsql:// URL and a token.
 *
 * Next reloads modules on every edit in dev, so the client is cached on globalThis —
 * otherwise each reload opens another handle to the same file.
 */
const globalForDb = globalThis as unknown as { client?: ReturnType<typeof createClient> };

const client =
  globalForDb.client ??
  createClient({
    url: process.env.DATABASE_URL ?? 'file:./data/ecc.db',
    authToken: process.env.DATABASE_AUTH_TOKEN,
  });

if (process.env.NODE_ENV !== 'production') globalForDb.client = client;

export const db = drizzle(client, { schema });
export { schema };
