'use client';

import Link, { useLinkStatus } from 'next/link';

/**
 * Every page here is server-rendered against Turso, so any navigation has a real gap
 * before it lands. This is the standard link for the whole app: identical to next/link,
 * plus a spinner while its own navigation is pending.
 *
 * The spinner inherits currentColor so it reads correctly on the dark header and on white.
 */
function Pending() {
  const { pending } = useLinkStatus();
  if (!pending) return null;

  return (
    <svg
      viewBox="0 0 24 24"
      aria-label="Loading"
      className="ml-1.5 inline h-3.5 w-3.5 shrink-0 animate-spin opacity-70"
    >
      <circle cx="12" cy="12" r="9" fill="none" stroke="currentColor" strokeWidth="3" opacity="0.3" />
      <path d="M21 12a9 9 0 0 0-9-9" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" />
    </svg>
  );
}

export function NavLink({
  href,
  className,
  children,
}: {
  href: string;
  className?: string;
  children: React.ReactNode;
}) {
  return (
    <Link href={href} className={className}>
      {children}
      <Pending />
    </Link>
  );
}
