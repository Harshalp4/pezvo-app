import { NavLink } from '@/components/nav-link';

import { getAttention, getBoard, getRecentFeed, type EnrichedTask } from '@/lib/queries';
import { NoteBadge, OwnerBadge, PriorityChip, StatusChip } from '@/components/chips';
import { formatDate, formatDateTime, isOpen } from '@/lib/status';

function Bucket({
  title, hint, tasks, tone,
}: { title: string; hint: string; tasks: EnrichedTask[]; tone: string }) {
  if (tasks.length === 0) return null;

  return (
    <section className="overflow-hidden rounded-xl border border-navy-200 bg-white">
      <div className={`flex flex-wrap items-baseline gap-3 border-l-4 px-5 py-3 ${tone}`}>
        <h2 className="font-medium text-navy-900">{title}</h2>
        <span className="rounded-full bg-navy-100 px-2 py-0.5 text-xs font-semibold tabular-nums text-navy-600">
          {tasks.length}
        </span>
        <span className="ml-auto text-xs text-navy-400">{hint}</span>
      </div>
      <ul className="divide-y divide-navy-100 px-2 py-1">
        {tasks.slice(0, 12).map((task) => (
          <li key={task.id} className="flex flex-wrap items-center gap-2 rounded-md px-3 py-2 transition-colors hover:bg-navy-100/70">
            <PriorityChip priority={task.priority} />
            <NavLink href={`/tasks/${task.id}`} className="min-w-0 flex-1 text-sm text-navy-800 hover:text-navy-600 hover:underline">
              {task.title}
            </NavLink>
            <NoteBadge count={task.noteCount} />
            <OwnerBadge name={task.ownerName} />
            {task.dueDate && <span className="text-xs tabular-nums text-navy-400">{formatDate(task.dueDate)}</span>}
            <StatusChip status={task.status} />
            {task.status === 'blocked' && task.blockedReason && (
              <span className="w-full truncate pl-1 text-xs text-red-600">Blocked — {task.blockedReason}</span>
            )}
          </li>
        ))}
        {tasks.length > 12 && (
          <li className="px-3 py-2 text-xs text-navy-400">and {tasks.length - 12} more</li>
        )}
      </ul>
    </section>
  );
}

export default async function AttentionPage() {
  const [attention, board, feed] = await Promise.all([getAttention(), getBoard(), getRecentFeed()]);

  const all = board.flatMap((p) => [...p.tasks, ...p.tasks.flatMap((t) => t.children)]);
  const counted = all.filter((t) => t.status !== 'not_applicable');
  const done = counted.filter((t) => t.status === 'done').length;
  const pct = counted.length === 0 ? 0 : Math.round((done / counted.length) * 100);

  const nothing =
    attention.overdue.length + attention.blocked.length + attention.dueSoon.length +
    attention.openP0.length + attention.toConfirm.length === 0;

  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-2xl font-semibold text-navy-900">What needs attention</h1>
        <p className="mt-1 text-sm text-navy-500">Each task appears once, in its most urgent bucket.</p>
      </div>

      <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
        {[
          { label: 'Overall progress', value: `${pct}%` },
          { label: 'Done', value: done },
          { label: 'Still open', value: counted.filter((t) => isOpen(t.status)).length },
          { label: 'Open P0', value: counted.filter((t) => t.priority === 'P0' && isOpen(t.status)).length },
        ].map((stat) => (
          <div key={stat.label} className="rounded-xl border border-navy-200 bg-white px-4 py-3">
            <p className="text-xs text-navy-500">{stat.label}</p>
            <p className="mt-1 text-2xl font-semibold tabular-nums text-navy-900">{stat.value}</p>
          </div>
        ))}
      </div>

      <div className="grid gap-6 lg:grid-cols-3">
        <div className="space-y-6 lg:col-span-2">
          {nothing && (
            <div className="rounded-xl border border-navy-200 bg-white px-5 py-8 text-center text-sm text-navy-500">
              Nothing overdue, blocked, or due in the next three days.
            </div>
          )}
          <Bucket title="Overdue" hint="past the due date" tasks={attention.overdue} tone="border-red-500" />
          <Bucket title="Blocked" hint="something is in the way" tasks={attention.blocked} tone="border-red-400" />
          <Bucket title="Due within 3 days" hint="closing fast" tasks={attention.dueSoon} tone="border-amber-500" />
          <Bucket title="Open P0" hint="critical, no date set" tasks={attention.openP0} tone="border-gold-500" />
          <Bucket title="To confirm" hint="nobody has verified these" tasks={attention.toConfirm} tone="border-navy-400" />
        </div>

        <section className="h-fit overflow-hidden rounded-xl border border-navy-200 bg-white">
          <div className="border-b border-navy-100 px-5 py-3">
            <h2 className="font-medium text-navy-900">Recent activity</h2>
            <p className="mt-0.5 text-xs text-navy-400">What the three of you changed last.</p>
          </div>
          {feed.length === 0 ? (
            <p className="px-5 py-8 text-center text-sm text-navy-400">
              No notes or changes yet. Open a task and add one.
            </p>
          ) : (
            <ul className="divide-y divide-navy-100">
              {feed.map((item) => (
                <li key={`${item.kind}-${item.id}`} className="px-5 py-3">
                  <div className="flex items-baseline gap-2">
                    <span className="text-xs font-semibold text-navy-800">{item.actorName}</span>
                    <span
                      className={`rounded px-1.5 py-0.5 text-[10px] font-medium ${
                        item.kind === 'note' ? 'bg-blue-100 text-blue-800' : 'bg-navy-100 text-navy-600'
                      }`}
                    >
                      {item.kind === 'note' ? 'note' : 'change'}
                    </span>
                    <span className="ml-auto text-[11px] tabular-nums text-navy-400">
                      {formatDateTime(item.createdAt)}
                    </span>
                  </div>
                  <NavLink
                    href={`/tasks/${item.taskId}`}
                    className="mt-1 block text-sm text-navy-700 hover:text-navy-900 hover:underline"
                  >
                    {item.taskTitle}
                  </NavLink>
                  <p className="mt-0.5 line-clamp-2 text-xs text-navy-500">{item.text}</p>
                </li>
              ))}
            </ul>
          )}
        </section>
      </div>
    </div>
  );
}
