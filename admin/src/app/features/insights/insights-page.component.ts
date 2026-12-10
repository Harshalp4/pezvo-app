import { Component, OnInit, computed, signal } from '@angular/core';
import { CommonModule, DatePipe, DecimalPipe } from '@angular/common';
import { RouterLink } from '@angular/router';
import { HttpClient } from '@angular/common/http';
import { environment } from '../../../environments/environment';

interface DayStats { visitors: number; signups: number; orders: number; revenue: number; conversion: number; }
interface FunnelStep { step: string; total: number; web: number; android: number; ios: number; }
interface TrendDay { day: string; visitors: number; signups: number; orders: number; }
interface CallBack { userId: string; name: string | null; phone: string; at: string; platform: string; subtotal: number | null; items: number | null; everOrdered: boolean; }
interface Visitor { userId: string; name: string | null; phone: string; lastSeen: string; platform: string; visits: number; furthest: string; orderedInPeriod: boolean; totalOrders: number; newCustomer: boolean; }
interface WinBack { userId: string; name: string | null; phone: string; lastOrderAt: string; daysSince: number; orders: number; spent: number; }
interface Insights {
  days: number;
  today: DayStats;
  yesterday: DayStats;
  funnel: FunnelStep[];
  trend: TrendDay[];
  callBack: CallBack[];
  winBack: WinBack[];
  visitors: Visitor[];
  guestVisitors: number;
  missedSearches: { term: string; count: number }[];
  offers: { label: string; people: number }[];
  sources: { source: string; orders: number; revenue: number }[];
}

const STEP_LABEL: Record<string, string> = {
  app_opened: 'Opened the app',
  service_viewed: 'Looked at a service',
  item_added: 'Added an item',
  checkout_started: 'Reached checkout',
  order_placed: 'Placed an order',
};

/**
 * Customer insights: who visits, where they drop off, who to call today.
 * Built for action, not vanity: every list ends in a call/WhatsApp button.
 */
@Component({
  selector: 'app-insights-page',
  standalone: true,
  imports: [CommonModule, DatePipe, DecimalPipe, RouterLink],
  template: `
    <div class="page">
      <header class="top">
        <div>
          <h1>Customer insights</h1>
          <p class="sub">Who uses the app, where they drop off, and who to call today.</p>
        </div>
        <div class="range" role="group" aria-label="Period">
          <button *ngFor="let d of ranges" type="button" [class.on]="days() === d" (click)="load(d)">{{ d === 1 ? 'Today' : 'Last ' + d + ' days' }}</button>
        </div>
      </header>

      <p *ngIf="loading()" class="muted">Loading…</p>
      <p *ngIf="error()" class="err">{{ error() }} <button class="link" type="button" (click)="load(days())">Try again</button></p>

      <ng-container *ngIf="data() as x">
        <!-- Today at a glance -->
        <section class="tiles" aria-label="Today compared with yesterday">
          <div class="tile" *ngFor="let k of kpis">
            <span class="k">{{ k.label }}</span>
            <span class="v">{{ k.money ? '₹' : '' }}{{ $any(x.today)[k.key] | number: '1.0-1' }}{{ k.pct ? '%' : '' }}</span>
            <span class="d" [class.up]="delta(x, k.key) > 0" [class.down]="delta(x, k.key) < 0">
              {{ delta(x, k.key) > 0 ? '▲' : delta(x, k.key) < 0 ? '▼' : '' }}
              Yesterday {{ k.money ? '₹' : '' }}{{ $any(x.yesterday)[k.key] | number: '1.0-1' }}{{ k.pct ? '%' : '' }}
            </span>
          </div>
        </section>
        <p class="hint">Today = since midnight (India time). Visitors = different people who opened the app or web app.</p>

        <div class="grid">
          <!-- Funnel -->
          <section class="card wide">
            <h2>Where people drop off</h2>
            <p class="blurb">{{ periodText() }}. Each step counts each person once.</p>
            <div class="funnel">
              <div class="frow" *ngFor="let s of x.funnel; let i = index">
                <div class="flabel">
                  <b>{{ label(s.step) }}</b>
                  <span class="muted">Web {{ s.web }} · Android {{ s.android }} · iPhone {{ s.ios }}</span>
                </div>
                <div class="fbar-wrap" [title]="label(s.step) + ': ' + s.total + ' people'">
                  <div class="fbar" [style.width.%]="pct(s.total, x.funnel[0].total)"></div>
                </div>
                <div class="fnum">
                  <b>{{ s.total }}</b>
                  <span class="drop" *ngIf="i > 0 && x.funnel[i - 1].total > 0">{{ keep(x.funnel[i - 1].total, s.total) }}% kept</span>
                </div>
              </div>
            </div>
            <p class="tip" *ngIf="biggestDrop() as b">Biggest drop: <b>{{ b.from }}</b> → <b>{{ b.to }}</b> ({{ b.lost }} people lost). Start fixing there.</p>
          </section>

          <!-- Trend: one chart per measure, never two scales on one axis -->
          <section class="card wide">
            <h2>Day by day</h2>
            <p class="blurb">{{ periodText() }}. Hover a bar for the number.</p>
            <div class="trends">
              <div class="trend" *ngFor="let m of trendMeasures">
                <div class="tl"><b>{{ m.label }}</b><span class="muted">{{ sum(x.trend, m.key) }} total</span></div>
                <div class="bars" role="img" [attr.aria-label]="m.label + ' per day'">
                  <div class="bcol" *ngFor="let t of x.trend" [title]="(t.day | date: 'EEE d MMM') + ': ' + $any(t)[m.key] + ' ' + m.label.toLowerCase()">
                    <div class="b" [style.height.%]="pct($any(t)[m.key], max(x.trend, m.key))"></div>
                  </div>
                </div>
                <div class="axis"><span>{{ x.trend[0]?.day | date: 'd MMM' }}</span><span>{{ x.trend[x.trend.length - 1]?.day | date: 'd MMM' }}</span></div>
              </div>
            </div>
          </section>

          <!-- Who opened the app -->
          <section class="card wide" id="visitors">
            <h2>Who opened the app <span class="count">{{ x.visitors.length }}</span><a class="more" routerLink="/visitors">See all &amp; history →</a></h2>
            <p class="blurb">{{ periodText() }}. Signed-in customers, most recent first, with how far they got.
              <span *ngIf="x.guestVisitors"> Plus {{ x.guestVisitors }} guest{{ x.guestVisitors === 1 ? '' : 's' }} who never signed in, so we can’t see who they are.</span></p>
            <div class="chips" role="group" aria-label="Filter visitors">
              <button type="button" *ngFor="let f of visitorFilters" [class.on]="vFilter() === f.key" (click)="vFilter.set(f.key)">{{ f.label }} <b>{{ countVisitors(x, f.key) }}</b></button>
            </div>
            <p class="empty" *ngIf="!filteredVisitors().length">Nobody matches this filter in this period.</p>
            <div class="scroll" *ngIf="filteredVisitors().length">
              <table>
                <thead><tr><th>Customer</th><th>Last seen</th><th>Got as far as</th><th>Orders</th><th></th></tr></thead>
                <tbody>
                  <tr *ngFor="let v of filteredVisitors()">
                    <td><a class="who" [routerLink]="['/customers', v.userId]">{{ v.name || 'No name' }}</a><span class="badge" *ngIf="v.newCustomer">New</span><span class="muted block">{{ v.phone }} · {{ device(v.platform) }} · {{ v.visits }} visit{{ v.visits === 1 ? '' : 's' }}</span></td>
                    <td>{{ v.lastSeen | date: 'EEE d MMM, h:mm a' }}</td>
                    <td>{{ v.furthest }}</td>
                    <td>{{ v.orderedInPeriod ? 'Ordered' : (v.totalOrders ? v.totalOrders + ' before' : 'Never') }}</td>
                    <td class="acts"><a class="btn" [href]="'tel:' + v.phone">Call</a><a class="btn ghost" [href]="wa(v.phone, v.name, v.totalOrders ? 'visit' : 'firstvisit')" target="_blank" rel="noopener">WhatsApp</a></td>
                  </tr>
                </tbody>
              </table>
            </div>
          </section>

          <!-- Call back -->
          <section class="card wide">
            <h2>Call back today <span class="count">{{ x.callBack.length }}</span></h2>
            <p class="blurb">Signed-in customers who reached checkout in the last 48 hours but didn’t place the order. A friendly call often saves the order.</p>
            <p class="empty" *ngIf="!x.callBack.length">Nobody is stuck at checkout right now.</p>
            <table *ngIf="x.callBack.length">
              <thead><tr><th>Customer</th><th>When</th><th>Cart</th><th>Device</th><th></th></tr></thead>
              <tbody>
                <tr *ngFor="let c of x.callBack">
                  <td><a class="who" [routerLink]="['/customers', c.userId]">{{ c.name || 'No name' }}</a><span class="muted block">{{ c.phone }} · {{ c.everOrdered ? 'Has ordered before' : 'Never ordered' }}</span></td>
                  <td>{{ c.at | date: 'EEE, h:mm a' }}</td>
                  <td>{{ c.items ?? '–' }} items{{ c.subtotal != null ? ' · ₹' + (c.subtotal | number: '1.0-0') : '' }}</td>
                  <td>{{ device(c.platform) }}</td>
                  <td class="acts"><a class="btn" [href]="'tel:' + c.phone">Call</a><a class="btn ghost" [href]="wa(c.phone, c.name, 'checkout')" target="_blank" rel="noopener">WhatsApp</a></td>
                </tr>
              </tbody>
            </table>
          </section>

          <!-- Win back -->
          <section class="card wide">
            <h2>Win back <span class="count">{{ x.winBack.length }}</span></h2>
            <p class="blurb">Customers who ordered before but not in the last 21 days. Highest spenders first.</p>
            <p class="empty" *ngIf="!x.winBack.length">Everyone who ordered has ordered recently.</p>
            <table *ngIf="x.winBack.length">
              <thead><tr><th>Customer</th><th>Last order</th><th>Orders</th><th>Spent</th><th></th></tr></thead>
              <tbody>
                <tr *ngFor="let w of x.winBack">
                  <td><a class="who" [routerLink]="['/customers', w.userId]">{{ w.name || 'No name' }}</a><span class="muted block">{{ w.phone }}</span></td>
                  <td>{{ w.daysSince }} days ago</td>
                  <td>{{ w.orders }}</td>
                  <td>₹{{ w.spent | number: '1.0-0' }}</td>
                  <td class="acts"><a class="btn" [href]="'tel:' + w.phone">Call</a><a class="btn ghost" [href]="wa(w.phone, w.name, 'winback')" target="_blank" rel="noopener">WhatsApp</a></td>
                </tr>
              </tbody>
            </table>
          </section>

          <section class="card">
            <h2>Searches with no result</h2>
            <p class="blurb">What customers looked for and didn’t find. Add these services or names.</p>
            <p class="empty" *ngIf="!x.missedSearches.length">No failed searches in this period.</p>
            <ul class="list"><li *ngFor="let m of x.missedSearches"><span>“{{ m.term }}”</span><b>{{ m.count }}×</b></li></ul>
          </section>

          <section class="card">
            <h2>Offers people use</h2>
            <p class="blurb">People who tapped or applied each offer.</p>
            <p class="empty" *ngIf="!x.offers.length">No offer activity in this period.</p>
            <ul class="list"><li *ngFor="let o of x.offers"><span>{{ o.label }}</span><b>{{ o.people }}</b></li></ul>
          </section>

          <section class="card">
            <h2>Where orders came from</h2>
            <p class="blurb">Orders in this period by source.</p>
            <p class="empty" *ngIf="!x.sources.length">No orders in this period.</p>
            <ul class="list"><li *ngFor="let s of x.sources"><span>{{ s.source }}</span><b>{{ s.orders }} · ₹{{ s.revenue | number: '1.0-0' }}</b></li></ul>
          </section>
        </div>
      </ng-container>
    </div>
  `,
  styles: [`
    :host { --ink: #1f2937; --muted: #5b6472; --line: #e5e7eb; --teal: #044f60; --teal2: #2a8a9c; --soft: #f4f8f9; }
    .page { padding: 24px 24px 64px; max-width: 1180px; }
    .top { display: flex; align-items: flex-end; justify-content: space-between; gap: 16px; flex-wrap: wrap; margin-bottom: 16px; }
    h1 { margin: 0 0 4px; font-size: 24px; }
    .sub { margin: 0; opacity: .75; }
    .range { display: flex; gap: 4px; background: #fff; border: 1px solid var(--line); border-radius: 12px; padding: 4px; }
    .range button { min-height: 36px; padding: 0 12px; border: 0; border-radius: 8px; background: transparent; color: var(--ink); font: inherit; font-size: 13px; font-weight: 600; cursor: pointer; }
    .range button.on { background: var(--teal); color: #fff; }
    .range button:focus-visible, .btn:focus-visible { outline: 3px solid #9fd3dc; outline-offset: 1px; }
    .tiles { display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); gap: 12px; }
    .tile { background: #fff; color: var(--ink); border: 1px solid var(--line); border-radius: 14px; padding: 14px 16px; display: flex; flex-direction: column; gap: 4px; }
    .k { font-size: 13px; color: var(--muted); font-weight: 600; }
    .v { font-size: 26px; font-weight: 700; font-variant-numeric: tabular-nums; }
    .d { font-size: 12.5px; color: var(--muted); }
    .d.up { color: #1f6f43; } .d.down { color: #b42318; }
    .hint { font-size: 12.5px; opacity: .7; margin: 8px 2px 16px; }
    .grid { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 16px; }
    .card { background: #fff; color: var(--ink); border: 1px solid var(--line); border-radius: 14px; padding: 18px 20px; min-width: 0; }
    .card.wide { grid-column: 1 / -1; }
    h2 { margin: 0; font-size: 17px; display: flex; align-items: center; gap: 8px; }
    .who { font-weight: 700; color: var(--ink); text-decoration: underline; text-decoration-color: #b9cdd2; text-underline-offset: 3px; }
    .who:hover { color: var(--teal); }
    .more { margin-left: auto; font-size: 13px; font-weight: 600; color: var(--teal); text-decoration: none; }
    .count { font-size: 12px; background: var(--soft); color: var(--teal); border-radius: 999px; padding: 2px 8px; }
    .blurb { margin: 4px 0 12px; color: var(--muted); font-size: 13.5px; }
    .muted { color: var(--muted); font-size: 12.5px; }
    .block { display: block; }
    .funnel { display: flex; flex-direction: column; gap: 10px; }
    .frow { display: grid; grid-template-columns: 220px 1fr 110px; gap: 14px; align-items: center; }
    .flabel { display: flex; flex-direction: column; font-size: 14px; }
    .fbar-wrap { height: 22px; background: var(--soft); border-radius: 4px; overflow: hidden; }
    .fbar { height: 100%; background: var(--teal2); border-radius: 0 4px 4px 0; min-width: 2px; }
    .fnum { display: flex; flex-direction: column; align-items: flex-end; font-variant-numeric: tabular-nums; }
    .drop { font-size: 12px; color: var(--muted); }
    .tip { margin: 14px 0 0; background: #fbf5ea; border: 1px solid #ecd9b5; color: #5c4216; border-radius: 10px; padding: 10px 12px; font-size: 13.5px; }
    .trends { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 20px; }
    .tl { display: flex; justify-content: space-between; align-items: baseline; font-size: 14px; margin-bottom: 8px; }
    .bars { height: 110px; display: flex; align-items: flex-end; gap: 2px; border-bottom: 1px solid var(--line); }
    .bcol { flex: 1; height: 100%; display: flex; align-items: flex-end; cursor: default; }
    .bcol:hover .b { background: var(--teal); }
    .b { width: 100%; background: var(--teal2); border-radius: 4px 4px 0 0; min-height: 1px; }
    .axis { display: flex; justify-content: space-between; font-size: 11.5px; color: var(--muted); margin-top: 4px; }
    table { width: 100%; border-collapse: collapse; font-size: 14px; }
    th { text-align: left; font-size: 12px; color: var(--muted); font-weight: 600; padding: 6px 8px; border-bottom: 1px solid var(--line); }
    td { padding: 10px 8px; border-bottom: 1px dashed #eef0f2; vertical-align: middle; }
    .acts { text-align: right; white-space: nowrap; }
    .btn { display: inline-flex; align-items: center; min-height: 36px; padding: 0 12px; border-radius: 9px; background: var(--teal); color: #fff; text-decoration: none; font-weight: 600; font-size: 13px; margin-left: 6px; border: 1px solid transparent; }
    .btn.ghost { background: #fff; color: var(--teal); border-color: #b9cdd2; }
    .chips { display: flex; flex-wrap: wrap; gap: 6px; margin: 0 0 10px; }
    .chips button { min-height: 36px; padding: 0 12px; border-radius: 999px; border: 1px solid var(--line); background: #fff; color: var(--ink); font: inherit; font-size: 13px; font-weight: 600; cursor: pointer; }
    .chips button b { color: var(--muted); margin-left: 4px; }
    .chips button.on { background: var(--teal); color: #fff; border-color: var(--teal); }
    .chips button.on b { color: #cfe7ec; }
    .badge { margin-left: 6px; font-size: 11px; font-weight: 700; background: #e7f6ee; color: #1f6f43; border-radius: 999px; padding: 1px 7px; }
    .scroll { overflow-x: auto; }
    .list { list-style: none; margin: 0; padding: 0; }
    .list li { display: flex; justify-content: space-between; gap: 12px; padding: 8px 0; border-bottom: 1px dashed #eef0f2; font-size: 14px; }
    .list li:last-child { border-bottom: 0; }
    .empty { color: var(--muted); font-size: 13.5px; margin: 0; }
    .err { color: #fca5a5; }
    .link { background: none; border: 0; color: inherit; text-decoration: underline; cursor: pointer; font: inherit; }
    @media (max-width: 1000px) { .tiles { grid-template-columns: repeat(2, minmax(0, 1fr)); } .grid, .trends { grid-template-columns: 1fr; } }
    @media (max-width: 700px) { .frow { grid-template-columns: 1fr; gap: 4px; } .fnum { align-items: flex-start; } table { font-size: 13px; } th:nth-child(4), td:nth-child(4) { display: none; } }
  `],
})
export class InsightsPageComponent implements OnInit {
  readonly ranges = [1, 7, 30];
  readonly kpis = [
    { key: 'visitors', label: 'Visitors', money: false, pct: false },
    { key: 'signups', label: 'New sign-ups', money: false, pct: false },
    { key: 'orders', label: 'Orders', money: false, pct: false },
    { key: 'revenue', label: 'Order value', money: true, pct: false },
    { key: 'conversion', label: 'Visitors who ordered', money: false, pct: true },
  ];
  readonly trendMeasures = [
    { key: 'visitors', label: 'Visitors' },
    { key: 'signups', label: 'Sign-ups' },
    { key: 'orders', label: 'Orders' },
  ];

  readonly visitorFilters = [
    { key: 'noorder', label: 'Didn’t order' },
    { key: 'all', label: 'All' },
    { key: 'new', label: 'New sign-ups' },
  ];
  readonly vFilter = signal('noorder');
  readonly days = signal(7);
  readonly data = signal<Insights | null>(null);
  readonly loading = signal(false);
  readonly error = signal('');

  readonly filteredVisitors = computed(() => this.pick(this.data()?.visitors ?? [], this.vFilter()));
  countVisitors(x: Insights, key: string) { return this.pick(x.visitors, key).length; }
  private pick(list: Visitor[], key: string) {
    if (key === 'noorder') return list.filter((v) => !v.orderedInPeriod);
    if (key === 'new') return list.filter((v) => v.newCustomer);
    return list;
  }

  readonly periodText = computed(() => (this.days() === 1 ? 'Today' : `Last ${this.days()} days`));

  readonly biggestDrop = computed(() => {
    const f = this.data()?.funnel ?? [];
    let best: { from: string; to: string; lost: number } | null = null;
    for (let i = 1; i < f.length; i++) {
      const lost = f[i - 1].total - f[i].total;
      if (lost > 0 && (!best || lost > best.lost)) best = { from: this.label(f[i - 1].step), to: this.label(f[i].step), lost };
    }
    return best;
  });

  constructor(private http: HttpClient) {}

  ngOnInit(): void { this.load(7); this.loadReadyHours(); }

  /** Standard turnaround from Settings → Delivery times, used in the WhatsApp opener. */
  readyHours = 48;
  private loadReadyHours() {
    this.http.get<{ data: Record<string, string> }>(`${environment.apiBaseUrl}/api/config`).subscribe({
      next: (r) => {
        const h = parseInt(r?.data?.['delivery_hours_standard'] ?? '', 10);
        if (h > 0) this.readyHours = h;
      },
      error: () => {},
    });
  }

  load(d: number) {
    this.days.set(d);
    this.loading.set(true);
    this.error.set('');
    this.http.get<{ data: Insights }>(`${environment.apiBaseUrl}/api/admin/insights?days=${d}`).subscribe({
      next: (r) => { this.data.set(r.data); this.loading.set(false); },
      error: () => { this.loading.set(false); this.error.set('Could not load insights.'); },
    });
  }

  label(step: string) { return STEP_LABEL[step] ?? step; }
  pct(v: number, of: number) { return of > 0 ? Math.max(0, Math.min(100, (100 * v) / of)) : 0; }
  keep(prev: number, cur: number) { return Math.round((100 * cur) / prev); }
  sum(rows: TrendDay[], key: string) { return rows.reduce((a, r) => a + ((r as any)[key] ?? 0), 0); }
  max(rows: TrendDay[], key: string) { return Math.max(1, ...rows.map((r) => (r as any)[key] ?? 0)); }
  delta(x: Insights, key: string) { return ((x.today as any)[key] ?? 0) - ((x.yesterday as any)[key] ?? 0); }
  device(p: string) { return p === 'ios' ? 'iPhone' : p === 'android' ? 'Android' : 'Web'; }

  /** WhatsApp link with a short, friendly opener the team can edit before sending. */
  wa(phone: string, name: string | null, kind: 'checkout' | 'winback' | 'visit' | 'firstvisit') {
    const digits = phone.replace(/\D/g, '');
    const to = digits.length === 10 ? '91' + digits : digits;
    const hi = name ? `Hi ${name.split(' ')[0]}` : 'Hi';
    const text = {
      checkout: `${hi}, this is Pezvo. We saw you were booking a pickup. Can we help you finish it?`,
      winback: `${hi}, this is Pezvo. It's been a while! Want us to pick up your laundry this week?`,
      visit: `${hi}, this is Pezvo. Thanks for checking the app! Want us to schedule a pickup for you?`,
      firstvisit: `${hi}, welcome to Pezvo! Happy to help you book your first pickup. Free pickup and delivery, ready in ${this.readyHours} hours.`,
    }[kind];
    return `https://wa.me/${to}?text=${encodeURIComponent(text)}`;
  }
}
