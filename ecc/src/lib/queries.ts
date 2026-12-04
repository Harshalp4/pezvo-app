import { and, asc, desc, eq, inArray, like, or, sql } from 'drizzle-orm';
import { db } from '@/db';
import { activity, notes, phases, tasks, users, type Task } from '@/db/schema';
import { isOpen, isOverdue, daysAway } from './status';

/** A task plus the two things a founder wants at a glance: is anyone talking about it, and whose is it. */
export type EnrichedTask = Task & { noteCount: number; ownerName: string | null };

export type TaskWithChildren = EnrichedTask & { children: EnrichedTask[] };
export type PhaseWithTasks = {
  id: number;
  number: number;
  name: string;
  description: string | null;
  tasks: TaskWithChildren[];
  done: number;
  total: number;
};

async function enrichment() {
  const [noteRows, userRows] = await Promise.all([
    db
      .select({ taskId: notes.taskId, n: sql<number>`count(*)` })
      .from(notes)
      .groupBy(notes.taskId),
    db.select({ id: users.id, name: users.name }).from(users),
  ]);

  const noteCounts = new Map(noteRows.map((r) => [r.taskId, Number(r.n)]));
  const names = new Map(userRows.map((r) => [r.id, r.name]));

  return (task: Task): EnrichedTask => ({
    ...task,
    noteCount: noteCounts.get(task.id) ?? 0,
    ownerName: task.ownerId ? names.get(task.ownerId) ?? null : null,
  });
}

export async function getBoard(): Promise<PhaseWithTasks[]> {
  const [allPhases, allTasks, enrich] = await Promise.all([
    db.select().from(phases).orderBy(asc(phases.number)),
    db.select().from(tasks).orderBy(asc(tasks.sortOrder)),
    enrichment(),
  ]);

  const childrenOf = new Map<string, EnrichedTask[]>();
  for (const task of allTasks) {
    if (!task.parentId) continue;
    const list = childrenOf.get(task.parentId) ?? [];
    list.push(enrich(task));
    childrenOf.set(task.parentId, list);
  }

  return allPhases.map((phase) => {
    const roots = allTasks.filter((t) => t.phaseId === phase.id && !t.parentId);
    const inPhase = allTasks.filter((t) => t.phaseId === phase.id);
    const countable = inPhase.filter((t) => t.status !== 'not_applicable');

    return {
      ...phase,
      tasks: roots.map((t) => ({ ...enrich(t), children: childrenOf.get(t.id) ?? [] })),
      done: countable.filter((t) => t.status === 'done').length,
      total: countable.length,
    };
  });
}

export type TaskFilters = {
  q?: string;
  status?: string;
  priority?: string;
  owner?: string;
};

export type SearchResult = EnrichedTask & { phaseNumber: number; phaseName: string };

export function hasFilters(f: TaskFilters): boolean {
  return Boolean(f.q?.trim() || f.status || f.priority || f.owner);
}

/** Filtering returns a flat list — when you are looking for something, phase grouping is in the way. */
export async function searchTasks(filters: TaskFilters): Promise<SearchResult[]> {
  const clauses = [];
  const q = filters.q?.trim();
  if (q) {
    const pattern = `%${q}%`;
    clauses.push(or(like(tasks.title, pattern), like(tasks.description, pattern)));
  }
  if (filters.status) clauses.push(eq(tasks.status, filters.status as Task['status']));
  if (filters.priority) clauses.push(eq(tasks.priority, filters.priority as Task['priority']));
  if (filters.owner === 'unassigned') clauses.push(sql`${tasks.ownerId} is null`);
  else if (filters.owner) clauses.push(eq(tasks.ownerId, filters.owner));

  const [rows, enrich] = await Promise.all([
    db
      .select({
        task: tasks,
        phaseNumber: phases.number,
        phaseName: phases.name,
      })
      .from(tasks)
      .innerJoin(phases, eq(phases.id, tasks.phaseId))
      .where(clauses.length ? and(...clauses) : undefined)
      .orderBy(asc(phases.number), asc(tasks.sortOrder))
      .limit(300),
    enrichment(),
  ]);

  return rows.map((r) => ({ ...enrich(r.task), phaseNumber: r.phaseNumber, phaseName: r.phaseName }));
}

export async function getTask(id: string) {
  const [task] = await db.select().from(tasks).where(eq(tasks.id, id)).limit(1);
  if (!task) return null;

  const [children, phase, taskNotes, history, everyone] = await Promise.all([
    db.select().from(tasks).where(eq(tasks.parentId, id)).orderBy(asc(tasks.sortOrder)),
    db.select().from(phases).where(eq(phases.id, task.phaseId)).limit(1),
    db
      .select({ id: notes.id, body: notes.body, createdAt: notes.createdAt, authorName: users.name })
      .from(notes)
      .innerJoin(users, eq(users.id, notes.authorId))
      .where(eq(notes.taskId, id))
      .orderBy(asc(notes.createdAt)),
    db
      .select({
        id: activity.id, field: activity.field, oldValue: activity.oldValue,
        newValue: activity.newValue, createdAt: activity.createdAt, actorName: users.name,
      })
      .from(activity)
      .innerJoin(users, eq(users.id, activity.actorId))
      .where(eq(activity.taskId, id))
      .orderBy(asc(activity.createdAt)),
    db.select().from(users).orderBy(asc(users.name)),
  ]);

  const parent = task.parentId
    ? (await db.select().from(tasks).where(eq(tasks.id, task.parentId)).limit(1))[0] ?? null
    : null;

  return { task, children, parent, phase: phase[0], notes: taskNotes, history, users: everyone };
}

export type Attention = {
  overdue: EnrichedTask[];
  blocked: EnrichedTask[];
  dueSoon: EnrichedTask[];
  toConfirm: EnrichedTask[];
  openP0: EnrichedTask[];
};

export async function getAttention(): Promise<Attention> {
  const [all, enrich] = await Promise.all([
    db.select().from(tasks).orderBy(asc(tasks.sortOrder)),
    enrichment(),
  ]);
  const open = all.filter((t) => isOpen(t.status)).map(enrich);

  const overdue = open.filter((t) => isOverdue(t.dueDate, t.status));
  const claimed = new Set(overdue.map((t) => t.id));

  const take = (predicate: (t: EnrichedTask) => boolean): EnrichedTask[] => {
    const picked = open.filter((t) => !claimed.has(t.id) && predicate(t));
    picked.forEach((t) => claimed.add(t.id));
    return picked;
  };

  return {
    overdue,
    blocked: take((t) => t.status === 'blocked'),
    dueSoon: take((t) => t.dueDate !== null && daysAway(t.dueDate) <= 3),
    openP0: take((t) => t.priority === 'P0'),
    toConfirm: take((t) => t.status === 'to_confirm'),
  };
}

export type FeedItem = {
  id: string;
  kind: 'note' | 'change';
  taskId: string;
  taskTitle: string;
  actorName: string;
  text: string;
  createdAt: string;
};

/**
 * What changed since you last looked. Three people working in parallel need this more
 * than they need another chart.
 */
export async function getRecentFeed(limit = 15): Promise<FeedItem[]> {
  const [noteRows, changeRows] = await Promise.all([
    db
      .select({
        id: notes.id, taskId: notes.taskId, taskTitle: tasks.title,
        actorName: users.name, text: notes.body, createdAt: notes.createdAt,
      })
      .from(notes)
      .innerJoin(tasks, eq(tasks.id, notes.taskId))
      .innerJoin(users, eq(users.id, notes.authorId))
      .orderBy(desc(notes.createdAt))
      .limit(limit),
    db
      .select({
        id: activity.id, taskId: activity.taskId, taskTitle: tasks.title,
        actorName: users.name, field: activity.field,
        oldValue: activity.oldValue, newValue: activity.newValue, createdAt: activity.createdAt,
      })
      .from(activity)
      .innerJoin(tasks, eq(tasks.id, activity.taskId))
      .innerJoin(users, eq(users.id, activity.actorId))
      .orderBy(desc(activity.createdAt))
      .limit(limit),
  ]);

  const items: FeedItem[] = [
    ...noteRows.map((r) => ({ ...r, kind: 'note' as const })),
    ...changeRows.map((r) => ({
      id: r.id, kind: 'change' as const, taskId: r.taskId, taskTitle: r.taskTitle,
      actorName: r.actorName, createdAt: r.createdAt,
      text: `${r.field}: ${r.oldValue ?? '—'} → ${r.newValue ?? '—'}`,
    })),
  ];

  return items
    .sort((a, b) => b.createdAt.localeCompare(a.createdAt))
    .slice(0, limit);
}

export async function getAllUsers() {
  return db.select().from(users).orderBy(asc(users.name));
}

export { inArray };
