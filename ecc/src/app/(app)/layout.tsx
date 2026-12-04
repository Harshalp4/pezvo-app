import { NavLink } from '@/components/nav-link';
import { requireUser } from '@/lib/auth';
import { signOut } from '@/lib/actions';
import { SignOutButton } from '@/components/sign-out-button';

export default async function AppLayout({ children }: { children: React.ReactNode }) {
  const user = await requireUser();

  return (
    <div className="min-h-screen">
      <header className="sticky top-0 z-10 border-b border-navy-800 bg-navy-950">
        <div className="mx-auto flex max-w-6xl items-center gap-6 px-6 py-3">
          <NavLink href="/" className="shrink-0">
            <span className="text-xs font-semibold uppercase tracking-[0.25em] text-gold-400">
              Pezvo
            </span>
            <span className="ml-2 text-sm font-medium text-white">Control Center</span>
          </NavLink>

          <nav className="flex gap-1 text-sm">
            <NavLink href="/" className="rounded-md px-3 py-1.5 text-navy-200 transition hover:bg-navy-800 hover:text-white">
              Attention
            </NavLink>
            <NavLink href="/tasks" className="rounded-md px-3 py-1.5 text-navy-200 transition hover:bg-navy-800 hover:text-white">
              All tasks
            </NavLink>
          </nav>

          <form action={signOut} className="ml-auto flex items-center gap-3">
            <NavLink
              href="/account"
              className="hidden text-xs text-navy-300 underline-offset-2 transition hover:text-white hover:underline sm:inline"
            >
              {user.name}
            </NavLink>
            <SignOutButton />
          </form>
        </div>
      </header>

      <main className="mx-auto max-w-6xl px-6 py-8">{children}</main>
    </div>
  );
}
