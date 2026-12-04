import { requireUser } from '@/lib/auth';
import { getAllUsers } from '@/lib/queries';
import { OwnerBadge } from '@/components/chips';
import { AddUserForm, ChangePasswordForm } from './account-forms';

export default async function AccountPage() {
  const [user, people] = await Promise.all([requireUser(), getAllUsers()]);

  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-2xl font-semibold text-navy-900">Account</h1>
        <p className="mt-1 text-sm text-navy-500">
          Signed in as {user.name} ({user.email}).
        </p>
      </div>

      <div className="grid gap-6 lg:grid-cols-2">
        <section className="h-fit rounded-xl border border-navy-200 bg-white p-5">
          <h2 className="font-medium text-navy-900">Change your password</h2>
          <p className="mb-4 mt-0.5 text-xs text-navy-400">
            Only changes your own login, not anyone else&apos;s.
          </p>
          <ChangePasswordForm />
        </section>

        <div className="space-y-6">
          <section className="rounded-xl border border-navy-200 bg-white p-5">
            <h2 className="font-medium text-navy-900">Who has access</h2>
            <ul className="mt-3 space-y-2">
              {people.map((p) => (
                <li key={p.id} className="flex items-center gap-2.5 text-sm">
                  <OwnerBadge name={p.name} />
                  <span className="text-navy-800">{p.name}</span>
                  <span className="text-xs text-navy-400">{p.email}</span>
                  {p.id === user.id && (
                    <span className="ml-auto rounded bg-navy-100 px-1.5 py-0.5 text-[10px] font-medium text-navy-600">
                      you
                    </span>
                  )}
                </li>
              ))}
            </ul>
            <p className="mt-3 text-xs text-navy-400">
              Everyone here can see and change everything. There are no roles.
            </p>
          </section>

          <section className="rounded-xl border border-navy-200 bg-white p-5">
            <h2 className="font-medium text-navy-900">Add someone</h2>
            <p className="mb-4 mt-0.5 text-xs text-navy-400">
              They get the same access you have.
            </p>
            <AddUserForm />
          </section>
        </div>
      </div>
    </div>
  );
}
