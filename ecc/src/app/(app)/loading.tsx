const bar = 'animate-pulse rounded bg-navy-100';

export default function LoadingAttention() {
  return (
    <div className="space-y-6">
      <div className="space-y-2">
        <div className={`${bar} h-7 w-64`} />
        <div className={`${bar} h-4 w-80`} />
      </div>

      <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
        {[0, 1, 2, 3].map((i) => (
          <div key={i} className="space-y-2 rounded-xl border border-navy-200 bg-white px-4 py-3">
            <div className={`${bar} h-3 w-24`} />
            <div className={`${bar} h-7 w-16`} />
          </div>
        ))}
      </div>

      <div className="grid gap-6 lg:grid-cols-3">
        <div className="space-y-6 lg:col-span-2">
          {[0, 1].map((i) => (
            <div key={i} className="rounded-xl border border-navy-200 bg-white p-5">
              <div className={`${bar} mb-4 h-5 w-32`} />
              <div className="space-y-2.5">
                {[0, 1, 2, 3].map((j) => <div key={j} className={`${bar} h-4 w-full`} />)}
              </div>
            </div>
          ))}
        </div>
        <div className="h-fit rounded-xl border border-navy-200 bg-white p-5">
          <div className={`${bar} mb-4 h-5 w-32`} />
          <div className="space-y-3">
            {[0, 1, 2, 3].map((j) => <div key={j} className={`${bar} h-10 w-full`} />)}
          </div>
        </div>
      </div>
    </div>
  );
}
