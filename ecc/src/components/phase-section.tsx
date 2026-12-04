'use client';

import { createContext, useCallback, useContext, useMemo, useState } from 'react';

type BoardState = {
  isOpen: (id: number) => boolean;
  toggle: (id: number) => void;
  expandAll: () => void;
  collapseAll: () => void;
  openCount: number;
  total: number;
};

const Ctx = createContext<BoardState | null>(null);

function useBoard(): BoardState {
  const ctx = useContext(Ctx);
  if (!ctx) throw new Error('PhaseSection must be used inside PhaseBoard');
  return ctx;
}

/**
 * Twenty-six phases and a thousand tasks. Collapsed by default, the page becomes a
 * one-screen overview of where PEZVO stands; expanding is one click from there.
 */
export function PhaseBoard({
  phaseIds,
  children,
}: {
  phaseIds: number[];
  children: React.ReactNode;
}) {
  const [open, setOpen] = useState<Set<number>>(new Set());

  const toggle = useCallback((id: number) => {
    setOpen((prev) => {
      const next = new Set(prev);
      if (!next.delete(id)) next.add(id);
      return next;
    });
  }, []);

  const value = useMemo<BoardState>(
    () => ({
      isOpen: (id) => open.has(id),
      toggle,
      expandAll: () => setOpen(new Set(phaseIds)),
      collapseAll: () => setOpen(new Set()),
      openCount: open.size,
      total: phaseIds.length,
    }),
    [open, phaseIds, toggle],
  );

  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function ExpandAllPhases() {
  const { expandAll, collapseAll, openCount } = useBoard();
  const anyOpen = openCount > 0;

  return (
    <button
      type="button"
      onClick={anyOpen ? collapseAll : expandAll}
      className="rounded-md border border-navy-200 bg-white px-3 py-1.5 text-xs font-medium text-navy-600 transition hover:border-navy-400 hover:text-navy-900"
    >
      {anyOpen ? 'Collapse all phases' : 'Expand all phases'}
    </button>
  );
}

export function PhaseSection({
  id,
  number,
  name,
  done,
  total,
  taskCount,
  children,
}: {
  id: number;
  number: number;
  name: string;
  done: number;
  total: number;
  taskCount: number;
  children: React.ReactNode;
}) {
  const { isOpen, toggle } = useBoard();
  const open = isOpen(id);
  const pct = total === 0 ? 0 : Math.round((done / total) * 100);

  return (
    <section className="overflow-hidden rounded-xl border border-navy-200 bg-white">
      <button
        type="button"
        onClick={() => toggle(id)}
        aria-expanded={open}
        className={`flex w-full flex-wrap items-center gap-3 px-4 py-3 text-left transition ${
          open ? 'border-b border-navy-100 bg-navy-50' : 'hover:bg-navy-50/60'
        }`}
      >
        <svg
          viewBox="0 0 20 20"
          fill="currentColor"
          aria-hidden
          className={`h-4 w-4 shrink-0 text-navy-400 transition-transform ${open ? 'rotate-90' : ''}`}
        >
          <path d="M7.5 5.5 12 10l-4.5 4.5V5.5Z" />
        </svg>

        <span className="shrink-0 rounded bg-navy-800 px-2 py-0.5 text-xs font-bold tabular-nums text-white">
          {String(number).padStart(2, '0')}
        </span>

        <span className="min-w-0 flex-1 font-medium text-navy-900">{name}</span>

        <span className="shrink-0 text-xs text-navy-400">
          {taskCount} {taskCount === 1 ? 'task' : 'tasks'}
        </span>

        <span className="flex shrink-0 items-center gap-2">
          <span className="h-1.5 w-24 overflow-hidden rounded-full bg-navy-200">
            <span
              className={`block h-full rounded-full transition-all ${pct === 100 ? 'bg-emerald-500' : 'bg-navy-700'}`}
              style={{ width: `${pct}%` }}
            />
          </span>
          <span className="w-14 text-right text-xs tabular-nums text-navy-500">
            {done}/{total}
          </span>
        </span>
      </button>

      {open && children}
    </section>
  );
}
