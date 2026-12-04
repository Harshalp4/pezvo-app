import type { Priority, Status } from '@/db/schema';

export const STATUS_META: Record<Status, { label: string; chip: string; dot: string }> = {
  not_started: { label: 'Not started', chip: 'bg-navy-100 text-navy-600', dot: 'bg-navy-300' },
  in_progress: { label: 'In progress', chip: 'bg-blue-100 text-blue-800', dot: 'bg-blue-500' },
  blocked: { label: 'Blocked', chip: 'bg-red-100 text-red-800', dot: 'bg-red-500' },
  to_confirm: { label: 'To confirm', chip: 'bg-amber-100 text-amber-800', dot: 'bg-amber-500' },
  done: { label: 'Done', chip: 'bg-emerald-100 text-emerald-800', dot: 'bg-emerald-500' },
  not_applicable: { label: 'N/A', chip: 'bg-navy-100 text-navy-400', dot: 'bg-navy-200' },
};

export const PRIORITY_META: Record<Priority, { label: string; chip: string }> = {
  P0: { label: 'P0', chip: 'bg-red-600 text-white' },
  P1: { label: 'P1', chip: 'bg-gold-500 text-navy-950' },
  P2: { label: 'P2', chip: 'bg-navy-200 text-navy-700' },
  P3: { label: 'P3', chip: 'bg-navy-100 text-navy-500' },
};

/** Open means it still needs someone. N/A is not open; neither is done. */
export function isOpen(status: Status): boolean {
  return status !== 'done' && status !== 'not_applicable';
}

export function isOverdue(dueDate: string | null, status: Status): boolean {
  if (!dueDate || !isOpen(status)) return false;
  return dueDate < today();
}

export function today(): string {
  return new Date().toISOString().slice(0, 10);
}

export function daysAway(dueDate: string): number {
  const ms = new Date(`${dueDate}T00:00:00Z`).getTime() - new Date(`${today()}T00:00:00Z`).getTime();
  return Math.round(ms / 86_400_000);
}

export function formatDate(value: string | null): string {
  if (!value) return '—';
  return new Date(value).toLocaleDateString('en-IN', {
    day: 'numeric', month: 'short', year: 'numeric',
  });
}

export function formatDateTime(value: string): string {
  return new Date(value).toLocaleString('en-IN', {
    day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit',
  });
}
