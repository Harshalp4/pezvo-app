import { redirect } from 'next/navigation';
import { currentUser } from '@/lib/auth';
import { LoginForm } from './login-form';

export default async function LoginPage() {
  if (await currentUser()) redirect('/');

  return (
    <main className="flex min-h-screen items-center justify-center bg-navy-950 p-6">
      <div className="w-full max-w-sm">
        <div className="mb-8 text-center">
          <p className="text-xs font-semibold uppercase tracking-[0.3em] text-gold-400">Pezvo</p>
          <h1 className="mt-2 text-2xl font-semibold text-white">Execution Control Center</h1>
        </div>
        <LoginForm />
      </div>
    </main>
  );
}
