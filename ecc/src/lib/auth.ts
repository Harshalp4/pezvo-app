import { redirect } from 'next/navigation';
import { eq } from 'drizzle-orm';
import { db } from '@/db';
import { users, type User } from '@/db/schema';
import { getSessionUserId } from './session';

export async function currentUser(): Promise<User | null> {
  const id = await getSessionUserId();
  if (!id) return null;
  const [user] = await db.select().from(users).where(eq(users.id, id)).limit(1);
  return user ?? null;
}

/**
 * Every page and action funnels through here. There are no roles: all three logins can do
 * everything. Identity exists so a note has an author and a change has a name against it.
 */
export async function requireUser(): Promise<User> {
  const user = await currentUser();
  if (!user) redirect('/login');
  return user;
}
