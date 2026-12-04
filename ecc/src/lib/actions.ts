'use server';

import { randomUUID } from 'node:crypto';
import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';
import { eq, sql } from 'drizzle-orm';
import bcrypt from 'bcryptjs';
import { db } from '@/db';
import { activity, notes, tasks, users, STATUSES, PRIORITIES, type Priority, type Status } from '@/db/schema';
import { requireUser } from './auth';
import { createSession, destroySession } from './session';

function fieldString(data: FormData, key: string): string {
  return (data.get(key) as string | null)?.trim() ?? '';
}

function nullable(data: FormData, key: string): string | null {
  const value = fieldString(data, key);
  return value === '' ? null : value;
}

async function record(
  taskId: string,
  actorId: string,
  field: string,
  oldValue: string | null,
  newValue: string | null,
): Promise<void> {
  if (oldValue === newValue) return;
  await db.insert(activity).values({
    id: randomUUID(), taskId, actorId, field, oldValue, newValue,
  });
}

export async function signIn(_prev: string | null, data: FormData): Promise<string | null> {
  const email = fieldString(data, 'email').toLowerCase();
  const password = fieldString(data, 'password');
  if (!email || !password) return 'Enter your email and password.';

  const [user] = await db.select().from(users).where(eq(users.email, email)).limit(1);
  // Same message either way — a login form should not confirm which emails exist.
  if (!user || !bcrypt.compareSync(password, user.passwordHash)) {
    return 'That email and password do not match.';
  }

  await createSession(user.id);
  redirect('/');
}

export async function signOut(): Promise<void> {
  await destroySession();
  redirect('/login');
}

export async function setStatus(taskId: string, status: Status): Promise<void> {
  const user = await requireUser();
  if (!STATUSES.includes(status)) return;

  const [task] = await db.select().from(tasks).where(eq(tasks.id, taskId)).limit(1);
  if (!task || task.status === status) return;

  await db
    .update(tasks)
    .set({
      status,
      completedAt: status === 'done' ? new Date().toISOString() : null,
      updatedAt: new Date().toISOString(),
    })
    .where(eq(tasks.id, taskId));

  await record(taskId, user.id, 'status', task.status, status);
  revalidatePath('/', 'layout');
}

export async function updateTask(data: FormData): Promise<void> {
  const user = await requireUser();
  const id = fieldString(data, 'id');

  const [task] = await db.select().from(tasks).where(eq(tasks.id, id)).limit(1);
  if (!task) return;

  const priority = fieldString(data, 'priority') as Priority;
  const next = {
    priority: PRIORITIES.includes(priority) ? priority : task.priority,
    ownerId: nullable(data, 'ownerId'),
    dueDate: nullable(data, 'dueDate'),
    blockedReason: nullable(data, 'blockedReason'),
    nextAction: nullable(data, 'nextAction'),
  };

  await db.update(tasks).set({ ...next, updatedAt: new Date().toISOString() }).where(eq(tasks.id, id));

  await record(id, user.id, 'priority', task.priority, next.priority);
  await record(id, user.id, 'due date', task.dueDate, next.dueDate);
  await record(id, user.id, 'owner', task.ownerId, next.ownerId);
  await record(id, user.id, 'next action', task.nextAction, next.nextAction);
  await record(id, user.id, 'blocked reason', task.blockedReason, next.blockedReason);

  revalidatePath('/', 'layout');
}

export async function addTask(data: FormData): Promise<void> {
  await requireUser();
  const title = fieldString(data, 'title');
  if (!title) return;

  const parentId = nullable(data, 'parentId');
  const phaseId = Number(fieldString(data, 'phaseId'));
  if (!Number.isFinite(phaseId)) return;

  const [{ max }] = await db
    .select({ max: sql<number>`coalesce(max(${tasks.sortOrder}), -1)` })
    .from(tasks)
    .where(parentId ? eq(tasks.parentId, parentId) : eq(tasks.phaseId, phaseId));

  const priority = fieldString(data, 'priority') as Priority;

  await db.insert(tasks).values({
    id: randomUUID(),
    // No seedKey: this row was created by a person, so re-seeding will never touch it.
    seedKey: null,
    phaseId,
    parentId,
    title,
    description: nullable(data, 'description'),
    priority: PRIORITIES.includes(priority) ? priority : 'P2',
    sortOrder: max + 1,
  });

  revalidatePath('/', 'layout');
}

export async function addNote(data: FormData): Promise<void> {
  const user = await requireUser();
  const taskId = fieldString(data, 'taskId');
  const body = fieldString(data, 'body');
  if (!taskId || !body) return;

  await db.insert(notes).values({ id: randomUUID(), taskId, authorId: user.id, body });
  revalidatePath(`/tasks/${taskId}`);
}

export type PasswordResult = { error?: string; ok?: boolean };

/**
 * Each person changes their own password, and must prove the current one first — otherwise
 * anyone leaving a laptop unlocked hands over the account permanently.
 */
export async function changePassword(
  _prev: PasswordResult | null,
  data: FormData,
): Promise<PasswordResult> {
  const user = await requireUser();

  const current = fieldString(data, 'currentPassword');
  const next = fieldString(data, 'newPassword');
  const confirm = fieldString(data, 'confirmPassword');

  if (!current || !next || !confirm) return { error: 'Fill in all three fields.' };
  if (!bcrypt.compareSync(current, user.passwordHash)) {
    return { error: 'That is not your current password.' };
  }
  if (next.length < 8) return { error: 'The new password must be at least 8 characters.' };
  if (next !== confirm) return { error: 'The two new passwords do not match.' };
  if (next === current) return { error: 'The new password is the same as the current one.' };

  await db
    .update(users)
    .set({ passwordHash: bcrypt.hashSync(next, 10) })
    .where(eq(users.id, user.id));

  return { ok: true };
}

export type AddUserResult = { error?: string; ok?: string };

/**
 * No roles, so anyone signed in can add a colleague. The three-founder model assumes the
 * people with logins trust each other; gating this would be ceremony without a threat.
 */
export async function addUser(
  _prev: AddUserResult | null,
  data: FormData,
): Promise<AddUserResult> {
  await requireUser();

  const name = fieldString(data, 'name');
  const email = fieldString(data, 'email').toLowerCase();
  const password = fieldString(data, 'password');

  if (!name || !email || !password) return { error: 'Fill in all three fields.' };
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return { error: 'That does not look like an email address.' };
  if (password.length < 8) return { error: 'The password must be at least 8 characters.' };

  const [existing] = await db.select().from(users).where(eq(users.email, email)).limit(1);
  if (existing) return { error: 'Someone already has that email address.' };

  await db.insert(users).values({
    id: randomUUID(),
    name,
    email,
    passwordHash: bcrypt.hashSync(password, 10),
  });

  revalidatePath('/account');
  return { ok: `${name} can now sign in with ${email}.` };
}
