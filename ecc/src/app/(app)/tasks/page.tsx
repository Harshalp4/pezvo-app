import { Suspense } from 'react';
import { NavLink } from '@/components/nav-link';

import { getAllUsers, getBoard, hasFilters, searchTasks, type TaskFilters as Filters } from '@/lib/queries';
import { BlockedReason, NoteBadge, OwnerBadge, PriorityChip } from '@/components/chips';
import { StatusSelect } from '@/components/status-select';
import { AddTask } from '@/components/add-task';
import { TaskFilters } from '@/components/task-filters';
import { ExpandCollapseAll, PhaseAccordion, TaskGroup } from '@/components/phase-accordion';
import { ExpandAllPhases, PhaseBoard, PhaseSection } from '@/components/phase-section';
import { formatDate, isOverdue } from '@/lib/status';
import type { EnrichedTask } from '@/lib/queries';

const ROW = 'flex flex-wrap items-center gap-2 rounded-md px-3 py-2 transition-colors hover:bg-navy-100/70';

function RowMeta({ task }: { task: EnrichedTask }) {
  return (
    <>
      <NoteBadge count={task.noteCount} />
      <OwnerBadge name={task.ownerName} />
      {task.dueDate && (
        <span
          className={`text-xs tabular-nums ${isOverdue(task.dueDate, task.status) ? 'font-medium text-red-600' : 'text-navy-400'}`}
        >
          {formatDate(task.dueDate)}
        </span>
      )}
      <StatusSelect taskId={task.id} status={task.status} />
    </>
  );
}

async function Results({ filters }: { filters: Filters }) {
  const results = await searchTasks(filters);

  return (
    <div className="overflow-hidden rounded-xl border border-navy-200 bg-white">
      <p className="border-b border-navy-100 bg-navy-50/60 px-5 py-2.5 text-xs text-navy-500">
        {results.length === 300 ? 'First 300 matches' : `${results.length} matching ${results.length === 1 ? 'task' : 'tasks'}`}
      </p>
      {results.length === 0 ? (
        <p className="px-5 py-8 text-center text-sm text-navy-400">Nothing matches those filters.</p>
      ) : (
        <ul className="divide-y divide-navy-100 px-2 py-1">
          {results.map((task) => (
            <li key={task.id} className="py-0.5">
              <div className={ROW}>
                <span className="shrink-0 rounded bg-navy-100 px-1.5 py-0.5 text-[10px] font-bold tabular-nums text-navy-600">
                  {String(task.phaseNumber).padStart(2, '0')}
                </span>
                <PriorityChip priority={task.priority} />
                <NavLink
                  href={`/tasks/${task.id}`}
                  className="min-w-0 flex-1 text-sm text-navy-900 hover:text-navy-600 hover:underline"
                >
                  {task.title}
                </NavLink>
                <RowMeta task={task} />
                <BlockedReason reason={task.status === 'blocked' ? task.blockedReason : null} />
              </div>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

async function Board() {
  const board = await getBoard();

  return (
    <PhaseBoard phaseIds={board.map((p) => p.id)}>
      <div className="mb-3 flex justify-end">
        <ExpandAllPhases />
      </div>

      <div className="space-y-3">
        {board.map((phase) => (
          <PhaseSection
            key={phase.id}
            id={phase.id}
            number={phase.number}
            name={phase.name}
            done={phase.done}
            total={phase.total}
            taskCount={phase.tasks.length}
          >
            <PhaseAccordion taskIds={phase.tasks.map((t) => t.id)}>
              {phase.description && (
                <p className="border-b border-navy-100 px-5 py-3 text-sm text-navy-500">
                  {phase.description}
                </p>
              )}

              <div className="flex justify-end border-b border-navy-100 px-5 py-2">
                <ExpandCollapseAll />
              </div>

              <ul className="divide-y divide-navy-100">
                {phase.tasks.map((task) => {
                  const countable = task.children.filter((c) => c.status !== 'not_applicable');
                  const doneCount = countable.filter((c) => c.status === 'done').length;

                  return (
                    <li key={task.id} className="px-2 py-1">
                      <TaskGroup
                        id={task.id}
                        done={doneCount}
                        total={countable.length}
                        header={
                          <>
                            <PriorityChip priority={task.priority} />
                            <NavLink
                              href={`/tasks/${task.id}`}
                              className="min-w-0 flex-1 text-sm font-medium text-navy-900 hover:text-navy-600 hover:underline"
                            >
                              {task.title}
                            </NavLink>
                            <RowMeta task={task} />
                            <BlockedReason reason={task.status === 'blocked' ? task.blockedReason : null} />
                          </>
                        }
                      >
                        {task.children.length === 0 ? (
                          <p className="mb-2 px-3 text-xs text-navy-400">No subtasks yet.</p>
                        ) : (
                          <ul className="mb-2 border-l-2 border-navy-200 pl-2">
                            {task.children.map((child) => (
                              <li
                                key={child.id}
                                className="flex flex-wrap items-center gap-2 border-b border-dotted border-navy-200 px-3 py-1.5 transition-colors last:border-b-0 odd:bg-navy-50/60 hover:bg-navy-100/70"
                              >
                                <NavLink
                                  href={`/tasks/${child.id}`}
                                  className="min-w-0 flex-1 text-sm text-navy-600 hover:text-navy-900 hover:underline"
                                >
                                  {child.title}
                                </NavLink>
                                <RowMeta task={child} />
                              </li>
                            ))}
                          </ul>
                        )}
                        <div className="px-3 pb-1">
                          <AddTask phaseId={phase.id} parentId={task.id} label="Add subtask" />
                        </div>
                      </TaskGroup>
                    </li>
                  );
                })}
              </ul>

              <div className="border-t border-navy-100 px-5 py-3">
                <AddTask phaseId={phase.id} label="Add task to this phase" />
              </div>
            </PhaseAccordion>
          </PhaseSection>
        ))}
      </div>
    </PhaseBoard>
  );
}

export default async function TasksPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const sp = await searchParams;
  const one = (k: string) => (typeof sp[k] === 'string' ? (sp[k] as string) : undefined);
  const filters: Filters = {
    q: one('q'), status: one('status'), priority: one('priority'), owner: one('owner'),
  };

  const people = await getAllUsers();
  const filtering = hasFilters(filters);

  return (
    <div className="space-y-4">
      <div>
        <h1 className="text-2xl font-semibold text-navy-900">All tasks</h1>
        <p className="mt-1 text-sm text-navy-500">
          {filtering ? 'Filtered results across every phase.' : 'Open a phase to see its tasks.'}
        </p>
      </div>

      <Suspense fallback={null}>
        <TaskFilters users={people.map((u) => ({ id: u.id, name: u.name }))} />
      </Suspense>

      {filtering ? <Results filters={filters} /> : <Board />}
    </div>
  );
}
