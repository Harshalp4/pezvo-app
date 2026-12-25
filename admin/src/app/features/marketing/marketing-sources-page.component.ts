import { Component, OnInit, computed, signal } from '@angular/core';
import { CommonModule, DecimalPipe } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { MarketingService, SourceRow, SourcesReport, csvCell, downloadBlob } from './marketing.service';

type SortKey = keyof SourceRow;

interface Column { key: SortKey; label: string; money?: boolean; pct?: boolean; hint?: string; }

const IST_MS = 5.5 * 60 * 60 * 1000;
/** Okabe–Ito (colour-blind safe), grey kept for "Other". */
const PALETTE = ['#0072B2', '#E69F00', '#009E73', '#CC79A7', '#56B4E9', '#D55E00'];
const OTHER = '#8A94A3';

function istToday(): Date {
  const d = new Date(Date.now() + IST_MS);
  return new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()));
}
function ymd(d: Date): string { return d.toISOString().slice(0, 10); }
function addDays(d: Date, n: number): Date { return new Date(d.getTime() + n * 86400000); }

/**
 * Marketing → Sources: which channels bring customers who order and come back,
 * and what each customer costs. Cohort = customers who signed up in the range.
 */
@Component({
  selector: 'app-marketing-sources-page',
  standalone: true,
  imports: [CommonModule, FormsModule, RouterLink, DecimalPipe],
  template: `
    <div class="page">
      <header class="top">
        <div>
          <h1>Marketing sources</h1>
          <p class="sub">Where new customers came from, how many ordered again, and what each one cost.</p>
        </div>
        <a class="btn ghost" routerLink="/marketing/channels">Channels, links &amp; QR</a>
      </header>

      <section class="bar" aria-label="Date range">
        <div class="presets" role="group" aria-label="Quick ranges">
          @for (p of presets; track p.key) {
            <button type="button" [class.on]="preset() === p.key" (click)="applyPreset(p.key)">{{ p.label }}</button>
          }
        </div>
        <label>From <input type="date" [(ngModel)]="from" (change)="custom()" /></label>
        <label>To <input type="date" [(ngModel)]="to" (change)="custom()" /></label>
      </section>

      @if (loading()) { <p class="muted">Loading…</p> }
      @if (error()) { <p class="err">{{ error() }} <button class="link" type="button" (click)="load()">Try again</button></p> }

      @if (data(); as x) {
        @if (!x.hasChannels || x.totals.signups === 0) {
          <div class="card empty">
            <b>{{ x.totals.signups === 0 ? 'No new customers in this range yet.' : 'No channels yet.' }}</b>
            <p>Create a channel and share its link or QR to start tracking. <a routerLink="/marketing/channels">Go to channels →</a></p>
          </div>
        }

        <section class="tiles" aria-label="Totals">
          <div class="tile"><span class="k">New customers</span><span class="v">{{ x.totals.signups | number }}</span></div>
          <div class="tile"><span class="k">Placed a first order</span><span class="v">{{ x.totals.firstOrders | number }}</span></div>
          <div class="tile"><span class="k">Ordered 2+ times</span><span class="v">{{ x.totals.repeatCustomers | number }}</span></div>
          <div class="tile"><span class="k">Revenue</span><span class="v">₹{{ x.totals.revenue | number: '1.0-0' }}</span></div>
          <div class="tile"><span class="k">Spend</span><span class="v">₹{{ x.totals.spend | number: '1.0-0' }}</span></div>
        </section>

        <section class="card">
          <div class="head">
            <h2>By {{ view() === 'type' ? 'type' : 'channel' }}</h2>
            <div class="presets" role="group" aria-label="Group rows">
              <button type="button" [class.on]="view() === 'channel'" (click)="view.set('channel')">By channel</button>
              <button type="button" [class.on]="view() === 'type'" (click)="view.set('type')">By type</button>
            </div>
            <button class="btn ghost" type="button" (click)="exportCsv(x)">Export CSV</button>
          </div>
          <div class="scroll">
            <table>
              <thead>
                <tr>
                  <th><button class="th" type="button" (click)="sortBy('label')">Source{{ arrow('label') }}</button></th>
                  @for (c of columns; track c.key) {
                    <th class="num" [attr.aria-sort]="sortKey() === c.key ? (sortAsc() ? 'ascending' : 'descending') : null">
                      <button class="th" type="button" [title]="c.hint || ''" (click)="sortBy(c.key)">{{ c.label }}{{ arrow(c.key) }}</button>
                    </th>
                  }
                </tr>
              </thead>
              <tbody>
                @for (r of sorted(); track r.key) {
                  <tr [class.dim]="!r.isActive">
                    <td>
                      <b>{{ r.label }}</b>
                      @if (view() === 'channel' && r.channelId) { <span class="muted"> · {{ r.type }}</span> }
                      @if (!r.isActive) { <span class="muted"> · off</span> }
                    </td>
                    @for (c of columns; track c.key) { <td class="num">{{ cell(r, c) }}</td> }
                  </tr>
                }
                @if (!sorted().length) {
                  <tr><td [attr.colspan]="columns.length + 1" class="muted">Nothing to show for this range.</td></tr>
                }
              </tbody>
              <tfoot>
                <tr>
                  <td><b>Total</b></td>
                  @for (c of columns; track c.key) { <td class="num"><b>{{ cell(x.totals, c) }}</b></td> }
                </tr>
              </tfoot>
            </table>
          </div>
          <p class="basis">
            Customers who signed up in this range; revenue = their delivered or paid orders (after discounts) up to today,
            cancelled excluded; discount = promo + student + old coin + Pezvo Cash + admin discounts on those orders; spend prorated
            by day; cost per customer = spend ÷ customers with a first order. Clicks and Android installs are counted inside the
            range. Credit goes to one source per customer: promo code &gt; Refer &amp; Earn &gt; install link &gt; likely iPhone
            click &gt; the customer’s own answer.
          </p>
        </section>

        <section class="card">
          <h2>New customers per week, by type</h2>
          @if (chart(); as ch) {
            @if (ch.max > 0) {
              <svg [attr.viewBox]="'0 0 ' + ch.w + ' ' + ch.h" class="chart" role="img"
                   [attr.aria-label]="'Stacked bars of new customers per week by channel type, ' + ch.bars.length + ' weeks'">
                @for (t of ch.ticks; track t.v) {
                  <line [attr.x1]="ch.left" [attr.x2]="ch.w - 8" [attr.y1]="t.y" [attr.y2]="t.y" class="grid" />
                  <text [attr.x]="ch.left - 6" [attr.y]="t.y + 4" text-anchor="end" class="axis">{{ t.v }}</text>
                }
                @for (b of ch.bars; track b.week) {
                  @for (s of b.segs; track s.type) {
                    <rect [attr.x]="b.x" [attr.y]="s.y" [attr.width]="b.bw" [attr.height]="s.h" [attr.fill]="s.color" rx="2">
                      <title>Week of {{ b.label }} · {{ s.type }}: {{ s.v }}</title>
                    </rect>
                  }
                  @if (b.total > 0) {
                    <text [attr.x]="b.x + b.bw / 2" [attr.y]="b.top - 5" text-anchor="middle" class="val">{{ b.total }}</text>
                  }
                  <text [attr.x]="b.x + b.bw / 2" [attr.y]="ch.h - 8" text-anchor="middle" class="axis">{{ b.label }}</text>
                }
              </svg>
              <ul class="legend">
                @for (l of ch.legend; track l.type) {
                  <li><span class="sw" [style.background]="l.color"></span>{{ l.type }} <b>{{ l.total }}</b></li>
                }
              </ul>
            } @else {
              <p class="muted">No new customers in this range.</p>
            }
          }
        </section>

        <div class="two">
          <section class="card">
            <h2>Salesperson leaderboard</h2>
            @if (x.salespeople.length) {
              <table>
                <thead><tr><th>#</th><th>Salesperson</th><th class="num">Link opens</th><th class="num">Signups</th><th class="num">First orders</th><th class="num">Repeat</th><th class="num">Revenue</th></tr></thead>
                <tbody>
                  @for (s of x.salespeople; track s.channelId; let i = $index) {
                    <tr [class.dim]="!s.isActive">
                      <td>{{ i + 1 }}</td>
                      <td><b>{{ s.salespersonName || s.name }}</b>@if (s.salespersonName && s.salespersonName !== s.name) { <div class="muted">{{ s.name }}</div> }</td>
                      <td class="num">{{ s.clicks }}</td>
                      <td class="num">{{ s.signups }}</td>
                      <td class="num">{{ s.firstOrders }}</td>
                      <td class="num">{{ s.repeatCustomers }}</td>
                      <td class="num">₹{{ s.revenue | number: '1.0-0' }}</td>
                    </tr>
                  }
                </tbody>
              </table>
            } @else {
              <p class="muted">Add a channel of type “Salesperson” for each person. Give them its QR, and customers can also pick them in the app.</p>
            }
          </section>

          <section class="card">
            <h2>“How did you hear about Pezvo?”</h2>
            @if (x.heardFrom.length) {
              <ul class="list">
                @for (h of x.heardFrom; track h.answer) {
                  <li>
                    <span>{{ h.answer }}</span>
                    <span><b>{{ h.count }}</b> <span class="muted">· {{ h.alsoTracked }} also tracked by link/code</span></span>
                  </li>
                }
              </ul>
            } @else {
              <p class="muted">No answers yet from customers who joined in this range.</p>
            }
            <h3>How customers were credited</h3>
            <ul class="list">
              @for (m of x.methods; track m.method) {
                <li><span>{{ m.label }}</span><b>{{ m.count }}</b></li>
              }
            </ul>
          </section>
        </div>

        <section class="card" aria-labelledby="refer-h">
          <h2 id="refer-h">Refer &amp; Earn</h2>
          @if (x.referrals; as rf) {
            @if (rf.signups > 0) {
              <div class="tiles inner" aria-label="Refer and Earn totals">
                <div class="tile"><span class="k">Friends who signed up</span><span class="v">{{ rf.signups | number }}</span></div>
                <div class="tile"><span class="k">Placed a first order</span><span class="v">{{ rf.firstOrders | number }}</span></div>
                <div class="tile"><span class="k">Ordered 2+ times</span><span class="v">{{ rf.repeatCustomers | number }}</span></div>
                <div class="tile"><span class="k">Revenue from friends</span><span class="v">₹{{ rf.revenue | number: '1.0-0' }}</span></div>
                <div class="tile">
                  <span class="k">Pezvo Cash given</span><span class="v">₹{{ (rf.rupeesToReferrers ?? 0) + (rf.rupeesToFriends ?? 0) | number: '1.0-0' }}</span>
                  <span class="muted">₹{{ (rf.rupeesToReferrers ?? 0) | number: '1.0-0' }} to referrers · ₹{{ (rf.rupeesToFriends ?? 0) | number: '1.0-0' }} to friends</span>
                </div>
                <div class="tile">
                  <span class="k">On hold</span><span class="v">₹{{ (rf.rupeesOnHold ?? 0) | number: '1.0-0' }}</span>
                  <span class="muted">Friends without a qualifying order yet, or waiting for a check</span>
                </div>
              </div>
              <p class="muted status">
                {{ rf.rewarded }} rewarded · {{ rf.pending ?? 0 }} on hold · {{ rf.awaitingCheck }} waiting for a check · {{ rf.rejected }} rejected
                @if (rf.coinsToReferrers + rf.coinsToFriends > 0) { · {{ rf.coinsToReferrers + rf.coinsToFriends | number }} coins paid before Pezvo Cash }
              </p>

              <h3>Top referrers</h3>
              <div class="scroll">
                <table>
                  <thead><tr><th>#</th><th>Referrer</th><th>Phone</th><th>Code</th><th class="num">Signups</th><th class="num">First orders</th><th class="num">Revenue from friends</th><th class="num">Pezvo Cash earned</th></tr></thead>
                  <tbody>
                    @for (t of rf.topReferrers; track t.customerId; let i = $index) {
                      <tr>
                        <td>{{ i + 1 }}</td>
                        <td><a [routerLink]="['/customers', t.customerId]">{{ t.name || 'Unnamed customer' }}</a></td>
                        <td class="nowrap">{{ t.phone || '—' }}</td>
                        <td><code>{{ t.referralCode || '—' }}</code></td>
                        <td class="num">{{ t.signups }}</td>
                        <td class="num">{{ t.firstOrders }}</td>
                        <td class="num">₹{{ t.revenue | number: '1.0-0' }}</td>
                        <td class="num">₹{{ (t.rupeesEarned ?? 0) | number: '1.0-0' }}@if (t.coinsEarned > 0) { <span class="muted"> + {{ t.coinsEarned | number }} coins</span> }</td>
                      </tr>
                    }
                  </tbody>
                </table>
              </div>
              <p class="basis">
                Friends who signed up with a referral code in this range (test customers left out). Their orders count up to
                today; revenue = delivered or paid orders after discounts, cancelled and test orders excluded. The person who shared
                the code gets Pezvo Cash once the friend’s order reaches the minimum (Settings → Rewards (₹)), on delivery or
                when placed, and after a check if checks are on. Top 20 referrers, most
                friends with a first order first.
              </p>
            } @else {
              <p class="muted">No referrals in this range yet. Customers share their code from Refer &amp; Earn in the app.</p>
            }
          }
        </section>
      }
    </div>
  `,
  styles: [`
    :host { --ink: #1f2937; --muted: #5b6472; --line: #e5e7eb; --teal: #044f60; --soft: #f4f8f9; }
    .page { padding: 24px 24px 64px; max-width: 1240px; }
    .top { display: flex; align-items: flex-end; justify-content: space-between; gap: 16px; flex-wrap: wrap; margin-bottom: 14px; }
    h1 { margin: 0 0 4px; font-size: 24px; }
    .sub { margin: 0; opacity: .75; }
    .bar { display: flex; flex-wrap: wrap; align-items: flex-end; gap: 12px; margin-bottom: 16px; }
    .bar label { display: flex; flex-direction: column; font-size: 12px; font-weight: 600; gap: 4px; opacity: .85; }
    input { padding: 7px 10px; border: 1px solid #cfd6dc; border-radius: 8px; font: inherit; font-size: 14px; color: var(--ink); background: #fff; }
    .presets { display: flex; gap: 4px; background: #fff; border: 1px solid var(--line); border-radius: 12px; padding: 4px; }
    .presets button { min-height: 34px; padding: 0 12px; border: 0; border-radius: 8px; background: transparent; color: var(--ink); font: inherit; font-size: 13px; font-weight: 600; cursor: pointer; }
    .presets button.on { background: var(--teal); color: #fff; }
    button:focus-visible, a:focus-visible, input:focus-visible { outline: 3px solid #9fd3dc; outline-offset: 1px; }
    .tiles { display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); gap: 12px; margin-bottom: 16px; }
    .tile { background: #fff; color: var(--ink); border: 1px solid var(--line); border-radius: 14px; padding: 12px 16px; display: flex; flex-direction: column; gap: 2px; }
    .k { font-size: 13px; color: var(--muted); font-weight: 600; }
    .v { font-size: 24px; font-weight: 700; font-variant-numeric: tabular-nums; }
    .card { background: #fff; color: var(--ink); border: 1px solid var(--line); border-radius: 14px; padding: 18px 20px; margin-bottom: 16px; min-width: 0; }
    .card.empty p { margin: 6px 0 0; color: var(--muted); }
    .card a { color: var(--teal); font-weight: 600; }
    .head { display: flex; align-items: center; gap: 12px; flex-wrap: wrap; margin-bottom: 10px; }
    .head h2 { margin-right: auto; }
    h2 { margin: 0 0 10px; font-size: 17px; }
    .head h2 { margin-bottom: 0; }
    h3 { margin: 16px 0 6px; font-size: 14px; }
    .scroll { overflow-x: auto; }
    table { width: 100%; border-collapse: collapse; font-size: 13.5px; }
    th { text-align: left; font-size: 12px; color: var(--muted); font-weight: 600; padding: 6px 8px; border-bottom: 1px solid var(--line); white-space: nowrap; }
    td { padding: 9px 8px; border-bottom: 1px dashed #eef0f2; }
    tfoot td { border-top: 2px solid var(--line); border-bottom: 0; }
    tr.dim td { opacity: .65; }
    .num { text-align: right; font-variant-numeric: tabular-nums; white-space: nowrap; }
    .th { background: none; border: 0; padding: 0; font: inherit; color: inherit; font-weight: 600; cursor: pointer; }
    .muted { color: var(--muted); font-size: 12.5px; }
    .basis { font-size: 12.5px; color: var(--muted); margin: 12px 0 0; line-height: 1.5; }
    .btn { display: inline-flex; align-items: center; min-height: 36px; padding: 0 14px; border-radius: 9px; background: var(--teal); color: #fff; text-decoration: none; font: inherit; font-weight: 600; font-size: 13px; border: 1px solid transparent; cursor: pointer; }
    .btn.ghost { background: #fff; color: var(--teal); border-color: #b9cdd2; }
    .link { background: none; border: 0; color: inherit; text-decoration: underline; cursor: pointer; font: inherit; }
    .err { color: #b42318; }
    .chart { width: 100%; height: auto; display: block; }
    .chart .grid { stroke: #eef0f2; }
    .chart .axis { font-size: 11px; fill: var(--muted); }
    .chart .val { font-size: 11px; font-weight: 700; fill: var(--ink); }
    .legend { list-style: none; padding: 0; margin: 10px 0 0; display: flex; flex-wrap: wrap; gap: 6px 16px; font-size: 13px; }
    .legend li { display: flex; align-items: center; gap: 6px; }
    .sw { width: 12px; height: 12px; border-radius: 3px; display: inline-block; }
    .tiles.inner { margin-bottom: 8px; }
    .status { margin: 0 0 4px; }
    .nowrap { white-space: nowrap; }
    code { font-size: 12.5px; background: var(--soft); padding: 2px 6px; border-radius: 6px; }
    .two { display: grid; grid-template-columns: 1.3fr 1fr; gap: 16px; }
    .list { list-style: none; margin: 0; padding: 0; }
    .list li { display: flex; justify-content: space-between; gap: 12px; padding: 7px 0; border-bottom: 1px dashed #eef0f2; font-size: 13.5px; }
    @media (max-width: 1000px) { .tiles { grid-template-columns: repeat(2, minmax(0, 1fr)); } .two { grid-template-columns: 1fr; } }
  `],
})
export class MarketingSourcesPageComponent implements OnInit {
  readonly presets = [
    { key: '7', label: '7 days' },
    { key: '30', label: '30 days' },
    { key: '90', label: '90 days' },
    { key: 'month', label: 'This month' },
    { key: 'last', label: 'Last month' },
  ];
  readonly columns: Column[] = [
    { key: 'clicks', label: 'Clicks / QR scans', hint: 'Tracked link opens in the range (link previews excluded)' },
    { key: 'androidInstalls', label: 'Android installs', hint: 'First app opens on Android that came through the link' },
    { key: 'signups', label: 'Signups' },
    { key: 'firstOrders', label: 'First orders', hint: 'Signups who placed at least one order (not cancelled)' },
    { key: 'repeatCustomers', label: 'Repeat (2+)' },
    { key: 'revenue', label: 'Revenue', money: true },
    { key: 'discount', label: 'Discount', money: true },
    { key: 'spend', label: 'Spend', money: true },
    { key: 'costPerCustomer', label: 'Cost / customer', money: true },
    { key: 'revenuePerCustomer', label: 'Revenue / customer', money: true },
    { key: 'repeatRate', label: 'Repeat rate', pct: true },
  ];

  from = '';
  to = '';
  readonly preset = signal('30');
  readonly view = signal<'channel' | 'type'>('channel');
  readonly sortKey = signal<SortKey>('firstOrders');
  readonly sortAsc = signal(false);
  readonly data = signal<SourcesReport | null>(null);
  readonly loading = signal(false);
  readonly error = signal('');

  readonly sorted = computed(() => {
    const x = this.data();
    if (!x) return [];
    const rows = [...(this.view() === 'type' ? x.byType : x.rows)];
    const k = this.sortKey();
    const dir = this.sortAsc() ? 1 : -1;
    return rows.sort((a, b) => {
      const av = a[k], bv = b[k];
      if (typeof av === 'string' || typeof bv === 'string') return String(av ?? '').localeCompare(String(bv ?? '')) * dir;
      // Blank (no customers) always last.
      if (av === null) return bv === null ? 0 : 1;
      if (bv === null) return -1;
      return ((av as number) - (bv as number)) * dir;
    });
  });

  readonly chart = computed(() => {
    const x = this.data();
    if (!x) return null;
    const weeks = x.weekly.weeks;
    const series = x.weekly.series.map((s, i) => ({
      ...s, color: s.type === 'Other' ? OTHER : PALETTE[i % PALETTE.length],
    }));
    const totals = weeks.map((_, wi) => series.reduce((a, s) => a + (s.counts[wi] ?? 0), 0));
    const max = Math.max(0, ...totals);
    const w = 760, h = 240, left = 34, top = 18, bottom = 26;
    const plotH = h - top - bottom;
    const slot = (w - left - 8) / Math.max(1, weeks.length);
    const bw = Math.max(6, Math.min(48, slot * 0.6));
    const scaleMax = Math.max(1, max);
    const y = (v: number) => top + plotH - (v / scaleMax) * plotH;
    const step = Math.max(1, Math.ceil(scaleMax / 4));
    const ticks = [] as { v: number; y: number }[];
    for (let v = 0; v <= scaleMax; v += step) ticks.push({ v, y: y(v) });
    const fmt = (iso: string) => new Date(iso + 'T00:00:00Z').toLocaleDateString('en-IN', { day: 'numeric', month: 'short', timeZone: 'UTC' });
    const bars = weeks.map((wk, wi) => {
      let acc = 0;
      const segs = series
        .map((s) => ({ type: s.type, v: s.counts[wi] ?? 0, color: s.color }))
        .filter((s) => s.v > 0)
        .map((s) => {
          const y0 = y(acc), y1 = y(acc + s.v);
          acc += s.v;
          return { ...s, y: y1, h: Math.max(0, y0 - y1) };
        });
      return { week: wk, label: fmt(wk), x: left + wi * slot + (slot - bw) / 2, bw, segs, total: totals[wi], top: y(totals[wi]) };
    });
    const legend = series.map((s) => ({ type: s.type, color: s.color, total: s.counts.reduce((a, b) => a + b, 0) }));
    return { w, h, left, max, ticks, bars, legend };
  });

  constructor(private svc: MarketingService) {}

  ngOnInit(): void { this.applyPreset('30'); }

  applyPreset(key: string): void {
    const today = istToday();
    let f: Date, t: Date = today;
    if (key === 'month') f = new Date(Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), 1));
    else if (key === 'last') {
      f = new Date(Date.UTC(today.getUTCFullYear(), today.getUTCMonth() - 1, 1));
      t = new Date(Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), 0));
    } else f = addDays(today, -(Number(key) - 1));
    this.from = ymd(f);
    this.to = ymd(t);
    this.preset.set(key);
    this.load();
  }

  custom(): void {
    if (!this.from || !this.to) return;
    this.preset.set('');
    this.load();
  }

  load(): void {
    this.loading.set(true);
    this.error.set('');
    this.svc.sources(this.from, this.to).subscribe({
      next: (r) => { this.data.set(r); this.loading.set(false); },
      error: (e) => { this.loading.set(false); this.error.set(e?.error?.message || 'Could not load marketing sources.'); },
    });
  }

  sortBy(k: SortKey): void {
    if (this.sortKey() === k) this.sortAsc.set(!this.sortAsc());
    else { this.sortKey.set(k); this.sortAsc.set(k === 'label'); }
  }

  arrow(k: SortKey): string { return this.sortKey() === k ? (this.sortAsc() ? ' ▲' : ' ▼') : ''; }

  cell(r: SourceRow, c: Column): string {
    const v = r[c.key] as number | null;
    if (v === null || v === undefined) return '—';
    if (c.pct) return `${v.toLocaleString('en-IN', { maximumFractionDigits: 1 })}%`;
    if (c.money) return '₹' + v.toLocaleString('en-IN', { maximumFractionDigits: 0 });
    return v.toLocaleString('en-IN');
  }

  exportCsv(x: SourcesReport): void {
    const head = ['Source', 'Type', ...this.columns.map((c) => c.label + (c.money ? ' (₹)' : c.pct ? ' (%)' : ''))];
    const line = (r: SourceRow) => [csvCell(r.label), csvCell(r.type), ...this.columns.map((c) => {
      const v = r[c.key] as number | null;
      return v === null || v === undefined ? '' : String(v);
    })].join(',');
    const csv = [head.map(csvCell).join(','), ...this.sorted().map(line), line(x.totals)].join('\r\n');
    downloadBlob(new Blob(['\ufeff' + csv], { type: 'text/csv;charset=utf-8' }),
      `pezvo-marketing-${this.view() === 'type' ? 'by-type' : 'by-channel'}-${x.from}-to-${x.to}.csv`);
  }
}
