const bar = 'animate-pulse rounded bg-navy-100';

export default function LoadingTasks() {
  return (
    <div className="space-y-4">
      <div className="space-y-2">
        <div className={`${bar} h-7 w-40`} />
        <div className={`${bar} h-4 w-72`} />
      </div>

      <div className="flex gap-2">
        {[56, 28, 28, 24].map((w, i) => (
          <div key={i} className={`${bar} h-8`} style={{ width: `${w * 4}px` }} />
        ))}
      </div>

      <div className="space-y-3">
        {Array.from({ length: 8 }).map((_, i) => (
          <div key={i} className="flex items-center gap-3 rounded-xl border border-navy-200 bg-white px-4 py-3">
            <div className={`${bar} h-4 w-4`} />
            <div className={`${bar} h-5 w-8`} />
            <div className={`${bar} h-4 flex-1 max-w-sm`} />
            <div className={`${bar} h-1.5 w-24`} />
          </div>
        ))}
      </div>
    </div>
  );
}
