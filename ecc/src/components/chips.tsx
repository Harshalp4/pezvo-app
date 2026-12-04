import { PRIORITY_META, STATUS_META } from '@/lib/status';
import type { Priority, Status } from '@/db/schema';

export function StatusChip({ status }: { status: Status }) {
  const meta = STATUS_META[status];
  return (
    <span className={`inline-flex shrink-0 items-center gap-1.5 rounded-full px-2 py-0.5 text-xs font-medium ${meta.chip}`}>
      <span className={`h-1.5 w-1.5 rounded-full ${meta.dot}`} />
      {meta.label}
    </span>
  );
}

export function PriorityChip({ priority }: { priority: Priority }) {
  const meta = PRIORITY_META[priority];
  return (
    <span className={`inline-flex shrink-0 rounded px-1.5 py-0.5 text-[10px] font-bold ${meta.chip}`}>
      {meta.label}
    </span>
  );
}

export function ProgressBar({ done, total }: { done: number; total: number }) {
  const pct = total === 0 ? 0 : Math.round((done / total) * 100);
  return (
    <div className="flex items-center gap-2">
      <div className="h-1.5 w-24 overflow-hidden rounded-full bg-navy-200">
        <div className="h-full rounded-full bg-navy-700 transition-all" style={{ width: `${pct}%` }} />
      </div>
      <span className="w-16 shrink-0 text-xs tabular-nums text-navy-500">
        {done}/{total}
      </span>
    </div>
  );
}

/** Visible proof that a task has been discussed. Silence and "nobody has looked" look identical without it. */
export function NoteBadge({ count }: { count: number }) {
  if (count === 0) return null;
  return (
    <span
      title={`${count} ${count === 1 ? 'note' : 'notes'}`}
      className="inline-flex shrink-0 items-center gap-1 rounded-full bg-navy-100 px-1.5 py-0.5 text-[10px] font-semibold text-navy-600"
    >
      <svg viewBox="0 0 20 20" fill="currentColor" aria-hidden className="h-3 w-3">
        <path d="M3 4.5A1.5 1.5 0 0 1 4.5 3h11A1.5 1.5 0 0 1 17 4.5v8a1.5 1.5 0 0 1-1.5 1.5H7.7l-3.2 2.7A.5.5 0 0 1 3.7 16v-2H3V4.5Z" />
      </svg>
      {count}
    </span>
  );
}

const OWNER_TONES = [
  'bg-blue-100 text-blue-800',
  'bg-purple-100 text-purple-800',
  'bg-teal-100 text-teal-800',
];

export function OwnerBadge({ name }: { name: string | null }) {
  if (!name) return null;
  const initials = name.split(' ').map((p) => p[0]).slice(0, 2).join('').toUpperCase();
  const tone = OWNER_TONES[name.charCodeAt(0) % OWNER_TONES.length];
  return (
    <span
      title={name}
      className={`inline-flex h-5 w-5 shrink-0 items-center justify-center rounded-full text-[9px] font-bold ${tone}`}
    >
      {initials}
    </span>
  );
}

/** A blocked task with no stated reason is just a task nobody wants to do. */
export function BlockedReason({ reason }: { reason: string | null }) {
  if (!reason) return null;
  return (
    <span className="w-full truncate text-xs text-red-600" title={reason}>
      Blocked — {reason}
    </span>
  );
}
