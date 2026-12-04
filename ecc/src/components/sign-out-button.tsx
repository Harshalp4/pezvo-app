'use client';

import { useFormStatus } from 'react-dom';

/** Signing out redirects through the server, so the click needs the same feedback links get. */
export function SignOutButton() {
  const { pending } = useFormStatus();

  return (
    <button
      disabled={pending}
      className="flex items-center gap-1.5 text-xs text-navy-400 underline-offset-2 transition hover:text-white hover:underline disabled:opacity-60"
    >
      {pending && (
        <svg viewBox="0 0 24 24" aria-label="Loading" className="h-3 w-3 shrink-0 animate-spin">
          <circle cx="12" cy="12" r="9" fill="none" stroke="currentColor" strokeWidth="3" opacity="0.3" />
          <path d="M21 12a9 9 0 0 0-9-9" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" />
        </svg>
      )}
      {pending ? 'Signing out…' : 'Sign out'}
    </button>
  );
}
