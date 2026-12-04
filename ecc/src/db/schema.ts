import { sql } from 'drizzle-orm';
import { index, integer, sqliteTable, text, uniqueIndex } from 'drizzle-orm/sqlite-core';

/**
 * Six statuses, deliberately. "To confirm" exists because a task nobody has actually
 * verified is not the same as one nobody has started, and seeding optimistically is how
 * a tracker starts lying to you.
 */
export const STATUSES = [
  'not_started',
  'in_progress',
  'blocked',
  'to_confirm',
  'done',
  'not_applicable',
] as const;
export type Status = (typeof STATUSES)[number];

export const PRIORITIES = ['P0', 'P1', 'P2', 'P3'] as const;
export type Priority = (typeof PRIORITIES)[number];

const now = sql`(strftime('%Y-%m-%dT%H:%M:%fZ','now'))`;

export const users = sqliteTable('users', {
  id: text('id').primaryKey(),
  name: text('name').notNull(),
  email: text('email').notNull(),
  passwordHash: text('password_hash').notNull(),
  createdAt: text('created_at').notNull().default(now),
}, (t) => [uniqueIndex('users_email_idx').on(t.email)]);

export const phases = sqliteTable('phases', {
  id: integer('id').primaryKey(),
  number: integer('number').notNull(),
  name: text('name').notNull(),
  description: text('description'),
});

/**
 * A subtask is a task with a parent. One table, one detail screen, and a subtask gets an
 * owner and a due date for free. Nesting is capped at one level in the UI on purpose.
 *
 * `seedKey` is what makes re-seeding safe: rows carrying one are content managed from the
 * YAML files, rows without one were created by a person in the app. Seeding rewrites the
 * former's wording and never touches anyone's status, owner or dates.
 */
export const tasks = sqliteTable('tasks', {
  id: text('id').primaryKey(),
  seedKey: text('seed_key'),
  phaseId: integer('phase_id').notNull().references(() => phases.id),
  parentId: text('parent_id'),
  title: text('title').notNull(),
  description: text('description'),
  status: text('status').$type<Status>().notNull().default('not_started'),
  priority: text('priority').$type<Priority>().notNull().default('P2'),
  ownerId: text('owner_id').references(() => users.id),
  dueDate: text('due_date'),
  completedAt: text('completed_at'),
  blockedReason: text('blocked_reason'),
  nextAction: text('next_action'),
  sortOrder: integer('sort_order').notNull().default(0),
  createdAt: text('created_at').notNull().default(now),
  updatedAt: text('updated_at').notNull().default(now),
}, (t) => [
  uniqueIndex('tasks_seed_key_idx').on(t.seedKey),
  index('tasks_phase_idx').on(t.phaseId),
  index('tasks_parent_idx').on(t.parentId),
  index('tasks_status_idx').on(t.status),
]);

export const notes = sqliteTable('notes', {
  id: text('id').primaryKey(),
  taskId: text('task_id').notNull().references(() => tasks.id, { onDelete: 'cascade' }),
  authorId: text('author_id').notNull().references(() => users.id),
  body: text('body').notNull(),
  createdAt: text('created_at').notNull().default(now),
}, (t) => [index('notes_task_idx').on(t.taskId)]);

export const activity = sqliteTable('activity', {
  id: text('id').primaryKey(),
  taskId: text('task_id').notNull().references(() => tasks.id, { onDelete: 'cascade' }),
  actorId: text('actor_id').notNull().references(() => users.id),
  field: text('field').notNull(),
  oldValue: text('old_value'),
  newValue: text('new_value'),
  createdAt: text('created_at').notNull().default(now),
}, (t) => [index('activity_task_idx').on(t.taskId)]);

export type Task = typeof tasks.$inferSelect;
export type User = typeof users.$inferSelect;
export type Phase = typeof phases.$inferSelect;
export type Note = typeof notes.$inferSelect;
