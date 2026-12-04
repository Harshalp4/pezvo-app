'use client';

import { createContext, useCallback, useContext, useMemo, useState } from 'react';

type AccordionState = {
  isOpen: (id: string) => boolean;
  toggle: (id: string) => void;
  expandAll: () => void;
  collapseAll: () => void;
  openCount: number;
  total: number;
};

const Ctx = createContext<AccordionState | null>(null);

function useAccordion(): AccordionState {
  const ctx = useContext(Ctx);
  if (!ctx) throw new Error('TaskGroup must be used inside PhaseAccordion');
  return ctx;
}

/**
 * One open/closed set per phase, so "expand all" is a single click rather than thirty.
 * The rows themselves are server-rendered and passed through as children.
 */
export function PhaseAccordion({
  taskIds,
  children,
}: {
  taskIds: string[];
  children: React.ReactNode;
}) {
  const [open, setOpen] = useState<Set<string>>(new Set());

  const toggle = useCallback((id: string) => {
    setOpen((prev) => {
      const next = new Set(prev);
      if (!next.delete(id)) next.add(id);
      return next;
    });
  }, []);

  const value = useMemo<AccordionState>(
    () => ({
      isOpen: (id) => open.has(id),
      toggle,
      expandAll: () => setOpen(new Set(taskIds)),
      collapseAll: () => setOpen(new Set()),
      openCount: open.size,
      total: taskIds.length,
    }),
    [open, taskIds, toggle],
  );

  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function ExpandCollapseAll() {
  const { expandAll, collapseAll, openCount, total } = useAccordion();
  const allOpen = openCount === total && total > 0;

  return (
    <button
      type="button"
      onClick={allOpen ? collapseAll : expandAll}
      className="rounded-md border border-navy-200 bg-white px-2.5 py-1 text-xs font-medium text-navy-600 transition hover:border-navy-400 hover:text-navy-900"
    >
      {allOpen ? 'Collapse all' : 'Expand all'}
    </button>
  );
}

export function TaskGroup({
  id,
  header,
  children,
  done,
  total,
}: {
  id: string;
  header: React.ReactNode;
  children: React.ReactNode;
  done: number;
  total: number;
}) {
  const { isOpen, toggle } = useAccordion();
  const open = isOpen(id);
  const complete = total > 0 && done === total;

  return (
    <div>
      <div className="flex flex-wrap items-center gap-2 rounded-md px-3 py-2 transition-colors hover:bg-navy-100/70">
        <button
          type="button"
          onClick={() => toggle(id)}
          aria-expanded={open}
          aria-label={open ? 'Collapse subtasks' : 'Expand subtasks'}
          className={`flex h-7 shrink-0 items-center gap-1 rounded-md border px-1.5 text-xs font-medium tabular-nums transition ${
            open
              ? 'border-navy-300 bg-navy-100 text-navy-800'
              : 'border-navy-200 bg-white text-navy-600 hover:border-navy-400 hover:bg-navy-50 hover:text-navy-900'
          }`}
        >
          <svg
            viewBox="0 0 20 20"
            fill="currentColor"
            aria-hidden
            className={`h-3.5 w-3.5 transition-transform ${open ? 'rotate-90' : ''}`}
          >
            <path d="M7.5 5.5 12 10l-4.5 4.5V5.5Z" />
          </svg>
          <span className={complete ? 'text-emerald-600' : undefined}>
            {total === 0 ? '0' : `${done}/${total}`}
          </span>
        </button>

        {header}
      </div>

      {open && <div className="mt-1 pl-8">{children}</div>}
    </div>
  );
}
