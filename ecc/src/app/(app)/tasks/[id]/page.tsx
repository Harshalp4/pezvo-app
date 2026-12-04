import { NavLink } from '@/components/nav-link';
import { notFound } from 'next/navigation';
import { getTask } from '@/lib/queries';
import { addNote, updateTask } from '@/lib/actions';
import { PriorityChip } from '@/components/chips';
import { StatusSelect } from '@/components/status-select';
import { AddTask } from '@/components/add-task';
import { formatDateTime } from '@/lib/status';
import { PRIORITIES } from '@/db/schema';

const input =
  'mt-1 w-full rounded-lg border border-navy-200 px-3 py-2 text-sm outline-none focus:border-navy-500';

export default async function TaskPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const data = await getTask(id);
  if (!data) notFound();

  const { task, children, parent, phase, notes, history, users } = data;

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-center gap-2 text-xs text-navy-500">
        <NavLink href="/tasks" className="hover:underline">All tasks</NavLink>
        <span>/</span>
        <span>{String(phase.number).padStart(2, '0')} {phase.name}</span>
        {parent && (
          <>
            <span>/</span>
            <NavLink href={`/tasks/${parent.id}`} className="hover:underline">{parent.title}</NavLink>
          </>
        )}
      </div>

      <div className="flex flex-wrap items-start gap-3">
        <PriorityChip priority={task.priority} />
        <h1 className="min-w-0 flex-1 text-2xl font-semibold text-navy-900">{task.title}</h1>
        <StatusSelect taskId={task.id} status={task.status} />
      </div>

      {task.description && (
        <p className="max-w-3xl whitespace-pre-line text-sm leading-relaxed text-navy-600">
          {task.description}
        </p>
      )}

      <div className="grid gap-6 lg:grid-cols-3">
        <div className="space-y-6 lg:col-span-2">
          {!parent && (
            <section className="rounded-xl border border-navy-200 bg-white p-5">
              <h2 className="mb-3 font-medium text-navy-900">Subtasks</h2>
              {children.length === 0 && (
                <p className="mb-3 text-sm text-navy-400">No subtasks yet.</p>
              )}
              <ul className="mb-3 space-y-2">
                {children.map((child) => (
                  <li key={child.id} className="flex flex-wrap items-center gap-3">
                    <NavLink
                      href={`/tasks/${child.id}`}
                      className="min-w-0 flex-1 text-sm text-navy-700 hover:underline"
                    >
                      {child.title}
                    </NavLink>
                    <StatusSelect taskId={child.id} status={child.status} />
                  </li>
                ))}
              </ul>
              <AddTask phaseId={phase.id} parentId={task.id} label="Add subtask" />
            </section>
          )}

          <section className="rounded-xl border border-navy-200 bg-white p-5">
            <h2 className="mb-1 font-medium text-navy-900">Notes</h2>
            <p className="mb-4 text-xs text-navy-400">
              Anyone signed in can add one. Notes are never edited or deleted.
            </p>

            <ul className="mb-4 space-y-3">
              {notes.length === 0 && <li className="text-sm text-navy-400">No notes yet.</li>}
              {notes.map((note) => (
                <li key={note.id} className="rounded-lg bg-navy-50 px-4 py-3">
                  <div className="mb-1 flex items-baseline gap-2">
                    <span className="text-xs font-semibold text-navy-800">{note.authorName}</span>
                    <span className="text-xs text-navy-400">{formatDateTime(note.createdAt)}</span>
                  </div>
                  <p className="whitespace-pre-line text-sm text-navy-700">{note.body}</p>
                </li>
              ))}
            </ul>

            <form action={addNote} className="space-y-2">
              <input type="hidden" name="taskId" value={task.id} />
              <textarea
                name="body"
                required
                rows={3}
                placeholder="What happened, what you found, what you agreed…"
                className={`${input} resize-y`}
              />
              <button className="rounded-lg bg-navy-800 px-4 py-2 text-sm font-medium text-white transition hover:bg-navy-700">
                Add note
              </button>
            </form>
          </section>

          <section className="rounded-xl border border-navy-200 bg-white p-5">
            <h2 className="mb-3 font-medium text-navy-900">History</h2>
            {history.length === 0 && <p className="text-sm text-navy-400">No changes recorded yet.</p>}
            <ul className="space-y-2">
              {history.map((entry) => (
                <li key={entry.id} className="flex flex-wrap gap-x-2 text-xs text-navy-500">
                  <span className="font-medium text-navy-700">{entry.actorName}</span>
                  <span>changed {entry.field}</span>
                  <span className="text-navy-400">
                    {entry.oldValue ?? 'nothing'} → {entry.newValue ?? 'nothing'}
                  </span>
                  <span className="ml-auto tabular-nums">{formatDateTime(entry.createdAt)}</span>
                </li>
              ))}
            </ul>
          </section>
        </div>

        <form action={updateTask} className="h-fit space-y-4 rounded-xl border border-navy-200 bg-white p-5">
          <input type="hidden" name="id" value={task.id} />
          <h2 className="font-medium text-navy-900">Details</h2>

          <label className="block">
            <span className="text-xs font-medium text-navy-500">Priority</span>
            <select name="priority" defaultValue={task.priority} className={input}>
              {PRIORITIES.map((p) => <option key={p} value={p}>{p}</option>)}
            </select>
          </label>

          <label className="block">
            <span className="text-xs font-medium text-navy-500">Owner</span>
            <select name="ownerId" defaultValue={task.ownerId ?? ''} className={input}>
              <option value="">Unassigned</option>
              {users.map((u) => <option key={u.id} value={u.id}>{u.name}</option>)}
            </select>
          </label>

          <label className="block">
            <span className="text-xs font-medium text-navy-500">Due date</span>
            <input type="date" name="dueDate" defaultValue={task.dueDate ?? ''} className={input} />
          </label>

          <label className="block">
            <span className="text-xs font-medium text-navy-500">Next action</span>
            <input
              name="nextAction"
              defaultValue={task.nextAction ?? ''}
              placeholder="The very next thing"
              className={input}
            />
          </label>

          <label className="block">
            <span className="text-xs font-medium text-navy-500">Blocked because</span>
            <input
              name="blockedReason"
              defaultValue={task.blockedReason ?? ''}
              placeholder="Only if blocked"
              className={input}
            />
          </label>

          <button className="w-full rounded-lg bg-navy-800 py-2 text-sm font-medium text-white transition hover:bg-navy-700">
            Save details
          </button>
        </form>
      </div>
    </div>
  );
}
