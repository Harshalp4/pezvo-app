'use client';

import { useRef, useState } from 'react';
import { addTask } from '@/lib/actions';
import { PRIORITIES } from '@/db/schema';

export function AddTask({
  phaseId,
  parentId = null,
  label,
}: {
  phaseId: number;
  parentId?: string | null;
  label: string;
}) {
  const [open, setOpen] = useState(false);
  const formRef = useRef<HTMLFormElement>(null);

  if (!open) {
    return (
      <button
        onClick={() => setOpen(true)}
        className="text-xs text-navy-400 transition hover:text-navy-700"
      >
        + {label}
      </button>
    );
  }

  return (
    <form
      ref={formRef}
      action={async (data) => {
        await addTask(data);
        formRef.current?.reset();
        setOpen(false);
      }}
      className="flex flex-wrap items-center gap-2"
    >
      <input type="hidden" name="phaseId" value={phaseId} />
      {parentId && <input type="hidden" name="parentId" value={parentId} />}
      <input
        name="title"
        required
        autoFocus
        placeholder={label}
        className="min-w-0 flex-1 rounded-md border border-navy-200 px-2 py-1 text-sm outline-none focus:border-navy-500"
      />
      <select
        name="priority"
        defaultValue={parentId ? 'P2' : 'P1'}
        className="rounded-md border border-navy-200 px-2 py-1 text-xs outline-none focus:border-navy-500"
      >
        {PRIORITIES.map((p) => (
          <option key={p} value={p}>{p}</option>
        ))}
      </select>
      <button className="rounded-md bg-navy-800 px-3 py-1 text-xs font-medium text-white transition hover:bg-navy-700">
        Add
      </button>
      <button
        type="button"
        onClick={() => setOpen(false)}
        className="px-1 text-xs text-navy-400 hover:text-navy-700"
      >
        Cancel
      </button>
    </form>
  );
}
