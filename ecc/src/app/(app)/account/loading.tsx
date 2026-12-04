const bar = 'animate-pulse rounded bg-navy-100';

export default function LoadingAccount() {
  return (
    <div className="space-y-6">
      <div className="space-y-2">
        <div className={`${bar} h-7 w-32`} />
        <div className={`${bar} h-4 w-64`} />
      </div>
      <div className="grid gap-6 lg:grid-cols-2">
        {[0, 1].map((col) => (
          <div key={col} className="space-y-4 rounded-xl border border-navy-200 bg-white p-5">
            <div className={`${bar} h-5 w-40`} />
            {[0, 1, 2].map((i) => (
              <div key={i} className="space-y-1.5">
                <div className={`${bar} h-3 w-24`} />
                <div className={`${bar} h-9 w-full`} />
              </div>
            ))}
          </div>
        ))}
      </div>
    </div>
  );
}
