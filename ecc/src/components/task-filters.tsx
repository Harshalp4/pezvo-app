'use client';

import { useRouter, useSearchParams } from 'next/navigation';
import { useEffect, useState } from 'react';
import { STATUSES, PRIORITIES } from '@/db/schema';
import { STATUS_META } from '@/lib/status';

const control =
  'rounded-md border border-navy-200 bg-white px-2.5 py-1.5 text-xs text-navy-700 outline-none focus:border-navy-500';

/** Finding one task among a thousand. Filters live in the URL so a view can be shared or bookmarked. */
export function TaskFilters({ users }: { users: { id: string; name: string }[] }) {
  const router = useRouter();
  const params = useSearchParams();
  const [q, setQ] = useState(params.get('q') ?? '');

  const set = (key: string, value: string) => {
    const next = new URLSearchParams(params.toString());
    if (value) next.set(key, value);
    else next.delete(key);
    router.replace(next.toString() ? `/tasks?${next}` : '/tasks', { scroll: false });
  };

  // Debounced so typing does not fire a query per keystroke.
  useEffect(() => {
    const current = params.get('q') ?? '';
    if (q === current) return;
    const timer = setTimeout(() => set('q', q), 250);
    return () => clearTimeout(timer);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [q]);

  const active =
    Boolean(params.get('q') || params.get('status') || params.get('priority') || params.get('owner'));

  return (
    <div className="flex flex-wrap items-center gap-2">
      <input
        value={q}
        onChange={(e) => setQ(e.target.value)}
        placeholder="Search tasks…"
        className={`${control} w-56`}
      />

      <select value={params.get('status') ?? ''} onChange={(e) => set('status', e.target.value)} className={control}>
        <option value="">Any status</option>
        {STATUSES.map((s) => (
          <option key={s} value={s}>{STATUS_META[s].label}</option>
        ))}
      </select>

      <select value={params.get('priority') ?? ''} onChange={(e) => set('priority', e.target.value)} className={control}>
        <option value="">Any priority</option>
        {PRIORITIES.map((p) => <option key={p} value={p}>{p}</option>)}
      </select>

      <select value={params.get('owner') ?? ''} onChange={(e) => set('owner', e.target.value)} className={control}>
        <option value="">Anyone</option>
        <option value="unassigned">Unassigned</option>
        {users.map((u) => <option key={u.id} value={u.id}>{u.name}</option>)}
      </select>

      {active && (
        <button
          onClick={() => { setQ(''); router.replace('/tasks', { scroll: false }); }}
          className="rounded-md px-2 py-1.5 text-xs text-navy-500 underline-offset-2 hover:text-navy-900 hover:underline"
        >
          Clear
        </button>
      )}
    </div>
  );
}
