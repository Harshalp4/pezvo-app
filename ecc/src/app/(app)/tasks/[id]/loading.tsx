const bar = 'animate-pulse rounded bg-navy-100';

export default function LoadingTask() {
  return (
    <div className="space-y-6">
      <div className={`${bar} h-3 w-72`} />

      <div className="flex items-center gap-3">
        <div className={`${bar} h-5 w-8`} />
        <div className={`${bar} h-7 flex-1 max-w-xl`} />
        <div className={`${bar} h-6 w-24`} />
      </div>

      <div className={`${bar} h-4 w-full max-w-3xl`} />
      <div className={`${bar} h-4 w-2/3 max-w-2xl`} />

      <div className="grid gap-6 lg:grid-cols-3">
        <div className="space-y-6 lg:col-span-2">
          {['Subtasks', 'Notes', 'History'].map((section) => (
            <div key={section} className="rounded-xl border border-navy-200 bg-white p-5">
              <p className="mb-4 text-sm font-medium text-navy-300">{section}</p>
              <div className="space-y-2.5">
                <div className={`${bar} h-4 w-full`} />
                <div className={`${bar} h-4 w-5/6`} />
                <div className={`${bar} h-4 w-3/4`} />
              </div>
            </div>
          ))}
        </div>

        <div className="h-fit space-y-4 rounded-xl border border-navy-200 bg-white p-5">
          <p className="text-sm font-medium text-navy-300">Details</p>
          {[0, 1, 2, 3, 4].map((i) => (
            <div key={i} className="space-y-1.5">
              <div className={`${bar} h-3 w-20`} />
              <div className={`${bar} h-9 w-full`} />
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}
