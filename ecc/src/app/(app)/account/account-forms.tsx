'use client';

import { useActionState } from 'react';
import { addUser, changePassword } from '@/lib/actions';

const field =
  'mt-1 w-full rounded-lg border border-navy-200 px-3 py-2 text-sm outline-none focus:border-navy-500';
const button =
  'rounded-lg bg-navy-800 px-4 py-2 text-sm font-medium text-white transition hover:bg-navy-700 disabled:opacity-60';

function Field({ label, ...props }: { label: string } & React.InputHTMLAttributes<HTMLInputElement>) {
  return (
    <label className="block">
      <span className="text-xs font-medium text-navy-500">{label}</span>
      <input {...props} className={field} />
    </label>
  );
}

export function ChangePasswordForm() {
  const [state, action, pending] = useActionState(changePassword, null);

  return (
    <form action={action} className="space-y-4">
      <Field label="Current password" name="currentPassword" type="password" autoComplete="current-password" required />
      <Field label="New password" name="newPassword" type="password" autoComplete="new-password" required minLength={8} />
      <Field label="Confirm new password" name="confirmPassword" type="password" autoComplete="new-password" required minLength={8} />

      {state?.error && <p className="text-sm text-red-600">{state.error}</p>}
      {state?.ok && <p className="text-sm text-emerald-700">Password changed. Use it next time you sign in.</p>}

      <button disabled={pending} className={button}>
        {pending ? 'Changing…' : 'Change password'}
      </button>
    </form>
  );
}

export function AddUserForm() {
  const [state, action, pending] = useActionState(addUser, null);

  return (
    <form action={action} className="space-y-4">
      <Field label="Name" name="name" required placeholder="Their full name" />
      <Field label="Email" name="email" type="email" required placeholder="name@pezvo.com" />
      <Field label="Initial password" name="password" type="password" required minLength={8} autoComplete="new-password" />
      <p className="text-xs text-navy-400">
        Tell them this password out of band. They can change it here once they sign in.
      </p>

      {state?.error && <p className="text-sm text-red-600">{state.error}</p>}
      {state?.ok && <p className="text-sm text-emerald-700">{state.ok}</p>}

      <button disabled={pending} className={button}>
        {pending ? 'Adding…' : 'Add person'}
      </button>
    </form>
  );
}
