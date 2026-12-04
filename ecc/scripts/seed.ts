/**
 * Idempotent seed.
 *
 * Content (title, description, phase, parent, ordering) is owned by the YAML files and is
 * rewritten on every run. State (status, priority, owner, dates) belongs to whoever is
 * using the app and is only ever set when a row is first created. That split is what lets
 * the task list keep being edited for months while the app is live, without anybody's
 * progress being quietly reset.
 */
import { randomUUID } from 'node:crypto';
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { createClient } from '@libsql/client';
import bcrypt from 'bcryptjs';
import { load } from 'js-yaml';
import { drizzle } from 'drizzle-orm/libsql';
import { migrate } from 'drizzle-orm/libsql/migrator';
import { eq } from 'drizzle-orm';
import { phases, tasks, users, type Priority, type Status } from '../src/db/schema';

type SeedTask = {
  key: string;
  title: string;
  description?: string;
  priority?: Priority;
  status?: Status;
  subtasks?: SeedTask[];
};

type SeedFile = {
  phase: { number: number; name: string; description?: string };
  tasks: SeedTask[];
};

const DB_URL = process.env.DATABASE_URL ?? 'file:./data/ecc.db';
const IS_LOCAL_FILE = DB_URL.startsWith('file:');

/**
 * A default password is fine on a file that never leaves this machine. It is not fine on a
 * hosted database behind a public URL, so seeding a remote database refuses to invent one.
 */
function seedPassword(): string {
  const given = process.env.SEED_PASSWORD;
  if (given && given.length >= 8) return given;
  if (given) {
    console.error('SEED_PASSWORD must be at least 8 characters.');
    process.exit(1);
  }
  if (!IS_LOCAL_FILE) {
    console.error(
      'Refusing to seed a remote database without SEED_PASSWORD.\n' +
      'Run:  SEED_PASSWORD="<a real password>" npm run seed',
    );
    process.exit(1);
  }
  console.warn('No SEED_PASSWORD set — using the local development default.');
  return 'pezvo-change-me';
}

const SEED_PASSWORD = seedPassword();

const PEOPLE = [
  { name: 'Harshal Patil', email: 'harshal.rpatil5@gmail.com' },
  { name: 'Founder Two', email: 'founder2@pezvo.com' },
  { name: 'Founder Three', email: 'founder3@pezvo.com' },
];

const client = createClient({ url: DB_URL, authToken: process.env.DATABASE_AUTH_TOKEN });
const db = drizzle(client);

let created = 0;
let refreshed = 0;

async function seedUsers(): Promise<void> {
  const hash = bcrypt.hashSync(SEED_PASSWORD, 10);
  // An explicit SEED_PASSWORD doubles as a password reset — otherwise the only password
  // these three logins could ever have would be the one set the first time they were created.
  const reset = Boolean(process.env.SEED_PASSWORD);

  for (const person of PEOPLE) {
    const [existing] = await db.select().from(users).where(eq(users.email, person.email)).limit(1);

    if (!existing) {
      await db.insert(users).values({ id: randomUUID(), ...person, passwordHash: hash });
      console.log(`  user   ${person.email}  (created)`);
      continue;
    }

    if (reset) {
      await db.update(users).set({ passwordHash: hash }).where(eq(users.id, existing.id));
      console.log(`  user   ${person.email}  (password reset)`);
    }
  }
}

async function seedTask(
  task: SeedTask,
  phaseId: number,
  parentId: string | null,
  order: number,
): Promise<void> {
  const [existing] = await db.select().from(tasks).where(eq(tasks.seedKey, task.key)).limit(1);

  if (existing) {
    // Content only. Status, priority, owner and dates are left exactly as the team left them.
    await db
      .update(tasks)
      .set({
        title: task.title,
        description: task.description ?? null,
        phaseId,
        parentId,
        sortOrder: order,
        updatedAt: new Date().toISOString(),
      })
      .where(eq(tasks.id, existing.id));
    refreshed += 1;
    await seedChildren(task, phaseId, existing.id);
    return;
  }

  const id = randomUUID();
  await db.insert(tasks).values({
    id,
    seedKey: task.key,
    phaseId,
    parentId,
    title: task.title,
    description: task.description ?? null,
    status: task.status ?? 'not_started',
    priority: task.priority ?? (parentId ? 'P2' : 'P1'),
    sortOrder: order,
  });
  created += 1;
  await seedChildren(task, phaseId, id);
}

async function seedChildren(task: SeedTask, phaseId: number, parentId: string): Promise<void> {
  const children = task.subtasks ?? [];
  for (let i = 0; i < children.length; i += 1) {
    await seedTask(children[i], phaseId, parentId, i);
  }
}

async function seedPhases(): Promise<void> {
  const dir = join(process.cwd(), 'seed');
  const files = readdirSync(dir).filter((f) => f.endsWith('.yaml')).sort();

  for (const file of files) {
    const parsed = load(readFileSync(join(dir, file), 'utf8')) as SeedFile;
    const { number, name, description } = parsed.phase;

    const [existing] = await db.select().from(phases).where(eq(phases.number, number)).limit(1);
    let phaseId: number;
    if (existing) {
      await db.update(phases).set({ name, description }).where(eq(phases.id, existing.id));
      phaseId = existing.id;
    } else {
      const [row] = await db.insert(phases).values({ number, name, description }).returning();
      phaseId = row.id;
    }

    for (let i = 0; i < parsed.tasks.length; i += 1) {
      await seedTask(parsed.tasks[i], phaseId, null, i);
    }
    console.log(`  phase  ${String(number).padStart(2, '0')}  ${name}`);
  }
}

async function main(): Promise<void> {
  console.log('Seeding PEZVO Execution Control Center…');
  await migrate(db, { migrationsFolder: './drizzle' });
  await seedUsers();
  await seedPhases();
  console.log(`\nDone. ${created} created, ${refreshed} refreshed.`);
  console.log(`Logins:   ${PEOPLE.map((p) => p.email).join(', ')}`);
  if (IS_LOCAL_FILE) console.log(`Password: ${SEED_PASSWORD}`);
  console.log('');
  client.close();
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
