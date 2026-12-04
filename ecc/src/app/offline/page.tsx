export const metadata = { title: 'Offline — PEZVO' };

export default function OfflinePage() {
  return (
    <main className="flex min-h-screen items-center justify-center bg-navy-50 p-6">
      <div className="max-w-sm rounded-xl border border-navy-200 bg-white p-8 text-center">
        <p className="text-xs font-semibold uppercase tracking-[0.3em] text-navy-800">Pezvo</p>
        <h1 className="mt-3 text-lg font-semibold text-navy-900">You are offline</h1>
        <p className="mt-2 text-sm text-navy-500">
          This app reads live data, so it does not keep an offline copy — showing yesterday&apos;s
          statuses as if they were current would be worse than showing nothing.
        </p>
        <p className="mt-4 text-sm text-navy-400">Reconnect and it will pick up where you were.</p>
      </div>
    </main>
  );
}
