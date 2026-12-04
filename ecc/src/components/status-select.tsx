'use client';

import { useTransition } from 'react';
import { STATUSES, type Status } from '@/db/schema';
import { STATUS_META } from '@/lib/status';
import { setStatus } from '@/lib/actions';

/**
 * The one control that gets used constantly, so it commits on change with no save button.
 */
export function StatusSelect({ taskId, status }: { taskId: string; status: Status }) {
  const [pending, start] = useTransition();

  return (
    <select
      value={status}
      disabled={pending}
      onChange={(e) => {
        const next = e.target.value as Status;
        start(() => {
          void setStatus(taskId, next);
        });
      }}
      className={`cursor-pointer rounded-full border-0 py-0.5 pl-2 pr-6 text-xs font-medium outline-none transition ${STATUS_META[status].chip} ${pending ? 'opacity-50' : ''}`}
    >
      {STATUSES.map((s) => (
        <option key={s} value={s} className="bg-white text-navy-900">
          {STATUS_META[s].label}
        </option>
      ))}
    </select>
  );
}
