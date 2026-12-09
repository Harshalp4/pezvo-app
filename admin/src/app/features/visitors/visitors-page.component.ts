import { Component, OnInit, computed, signal } from '@angular/core';
import { CommonModule, DatePipe, DecimalPipe } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { HttpClient, HttpParams } from '@angular/common/http';
import { ActivatedRoute, Router } from '@angular/router';
import { environment } from '../../../environments/environment';

interface VisitorRow {
  userId: string; name: string | null; phone: string; joinedAt: string;
  firstSeen: string; lastSeen: string; platform: string; visits: number; actions: number;
  furthest: string; ordersInRange: number; totalOrders: number; isNew: boolean;
}
interface VisitorPage { from: string; to: string; page: number; pageSize: number; total: number; items: VisitorRow[]; }
interface HistoryEvent { name: string; screen: string | null; platform: string; session: string | null; at: string; detail: string | null; }
interface HistoryOrder { id: string; orderNumber: string; createdAt: string; status: string; totalAmount: number; }
interface History { user: { userId: string; name: string | null; phone: string; joinedAt: string }; events: HistoryEvent[]; orders: HistoryOrder[]; }

/** What each tracked action means, in plain words. Unknown names fall back to a tidy version of the name. */
const LABELS: Record<string, string> = {
  app_opened: 'Opened the app', screen_viewed: 'Viewed a screen', service_viewed: 'Looked at a service',
  home_service_tapped: 'Tapped a service on Home', item_added: 'Added an item', item_removed: 'Removed an item',
  checkout_started: 'Reached checkout', order_placed: 'Placed an order', order_failed: 'Order failed',
  search: 'Searched', coupon_applied: 'Applied a coupon', offer_ribbon_tapped: 'Tapped an offer ribbon',
  festive_banner_tapped: 'Tapped the festive banner', book_pickup_tapped: 'Tapped Book pickup',
  book_again_tapped: 'Tapped Book again', choose_services_tapped: 'Tapped Choose services',
  continue_booking_tapped: 'Tapped Continue booking', category_filtered: 'Filtered a category',
  service_switched: 'Switched service', push_opened: 'Opened a notification', gift_card_redeemed: 'Redeemed a gift card',
  guest_login_at_checkout: 'Signed in at checkout', wallet_parked_for_coupon: 'Chose coupon over wallet',
  coupon_removed_for_wallet: 'Chose wallet over coupon',
};
const KEY_EVENTS = new Set(['order_placed', 'checkout_started', 'item_added', 'search', 'coupon_applied', 'order_failed']);

@Component({
  selector: 'app-visitors-page',
  standalone: true,
  imports: [CommonModule, FormsModule, DatePipe, DecimalPipe],
  template: `
    <div class="page">
      <header class="top">
        <div>
          <h1>App visitors</h1>
          <p class="sub">Every signed-in customer who used the app or web app, with their full history.</p>
        </div>
      </header>

      <section class="bar" aria-label="Filters">
        <input class="search" type="search" placeholder="Search name or phone" aria-label="Search name or phone"
          [ngModel]="q()" (ngModelChange)="q.set($event); debounced()" />
        <label class="date">From <input type="date" [ngModel]="from()" (ngModelChange)="from.set($event); reload()" /></label>
        <label class="date">To <input type="date" [ngModel]="to()" (ngModelChange)="to.set($event); reload()" /></label>
        <div class="quick" role="group" aria-label="Quick ranges">
          <button type="button" *ngFor="let r of ranges" (click)="quick(r.days)">{{ r.label }}</button>
        </div>
        <div class="chips" role="group" aria-label="Show">
          <button type="button" *ngFor="let f of filters" [class.on]="filter() === f.key" (click)="filter.set(f.key); reload()">{{ f.label }}</button>
        </div>
      </section>

      <div class="layout" [class.with-panel]="selected()">
        <section class="card list">
          <div class="listhead">
            <b>{{ data()?.total ?? 0 }} customer{{ data()?.total === 1 ? '' : 's' }}</b>
            <span class="muted" *ngIf="data()">{{ data()!.from | date: 'd MMM' }} – {{ data()!.to | date: 'd MMM y' }}</span>
          </div>
          <p class="muted pad" *ngIf="loading()">Loading…</p>
          <p class="err pad" *ngIf="error()">{{ error() }}</p>
          <p class="empty pad" *ngIf="!loading() && data() && !data()!.items.length">Nobody matches. Try a longer date range or another filter.</p>
          <div class="scroll" *ngIf="data()?.items?.length">
            <table>
              <thead><tr><th>Customer</th><th>Last seen</th><th>Visits</th><th>Got as far as</th><th>Orders</th><th></th></tr></thead>
              <tbody>
                <tr *ngFor="let v of data()!.items" [class.sel]="selected() === v.userId" (click)="open(v.userId)" tabindex="0" (keydown.enter)="open(v.userId)">
                  <td><b>{{ v.name || 'No name' }}</b><span class="badge" *ngIf="v.isNew">New</span>
                    <span class="muted block">{{ v.phone }} · {{ device(v.platform) }}</span></td>
                  <td class="nw">{{ v.lastSeen | date: 'd MMM, h:mm a' }}</td>
                  <td>{{ v.visits }}</td>
                  <td>{{ v.furthest }}</td>
                  <td>{{ v.ordersInRange ? v.ordersInRange + ' in range' : (v.totalOrders ? v.totalOrders + ' before' : 'Never') }}</td>
                  <td class="acts" (click)="$event.stopPropagation()">
                    <a class="btn" [href]="'tel:' + v.phone">Call</a>
                    <a class="btn ghost" [href]="wa(v.phone, v.name, v.totalOrders > 0)" target="_blank" rel="noopener">WhatsApp</a>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
          <div class="pager" *ngIf="pages() > 1">
            <button type="button" class="btn ghost" [disabled]="page() <= 1" (click)="go(page() - 1)">Previous</button>
            <span class="muted">Page {{ page() }} of {{ pages() }}</span>
            <button type="button" class="btn ghost" [disabled]="page() >= pages()" (click)="go(page() + 1)">Next</button>
          </div>
        </section>

        <aside class="card panel" *ngIf="selected()" aria-label="Customer history">
          <div class="phead">
            <div *ngIf="history() as h">
              <h2>{{ h.user.name || 'No name' }}</h2>
              <p class="muted">{{ h.user.phone }} · joined {{ h.user.joinedAt | date: 'd MMM y' }}</p>
            </div>
            <button type="button" class="x" aria-label="Close history" (click)="close()">✕</button>
          </div>
          <p class="muted" *ngIf="historyLoading()">Loading history…</p>
          <ng-container *ngIf="history() as h">
            <div class="acts left">
              <a class="btn" [href]="'tel:' + h.user.phone">Call</a>
              <a class="btn ghost" [href]="wa(h.user.phone, h.user.name, h.orders.length > 0)" target="_blank" rel="noopener">WhatsApp</a>
            </div>
            <h3>Orders ({{ h.orders.length }})</h3>
            <p class="empty" *ngIf="!h.orders.length">No orders yet.</p>
            <ul class="orders"><li *ngFor="let o of allOrders() ? h.orders : h.orders.slice(0, 5)"><b>{{ o.orderNumber }}</b><span>{{ o.createdAt | date: 'd MMM, h:mm a' }}</span><span>{{ pretty(o.status) }}</span><span>₹{{ o.totalAmount | number: '1.0-0' }}</span></li></ul>
            <button type="button" class="link" *ngIf="h.orders.length > 5" (click)="allOrders.set(!allOrders())">{{ allOrders() ? 'Show fewer' : 'Show all ' + h.orders.length + ' orders' }}</button>
            <h3>App activity (latest first)</h3>
            <label class="toggle"><input type="checkbox" [ngModel]="allSteps()" (ngModelChange)="allSteps.set($event)" /> Show every screen</label>
            <p class="empty" *ngIf="!timeline().length">No app activity recorded.</p>
            <div class="day" *ngFor="let d of timeline()">
              <div class="dayh">{{ d.day | date: 'EEEE, d MMM y' }}</div>
              <ol class="tl">
                <li *ngFor="let e of d.events" [class.key]="isKey(e.name)">
                  <span class="t">{{ e.at | date: 'h:mm a' }}</span>
                  <span class="what">{{ label(e.name) }}<span class="det" *ngIf="e.detail"> · {{ e.detail }}</span></span>
                  <span class="dev">{{ device(e.platform) }}</span>
                </li>
              </ol>
            </div>
            <p class="muted small">Shows the latest 500 actions.</p>
          </ng-container>
        </aside>
      </div>
    </div>
  `,
  styles: [`
    :host { --ink: #1f2937; --muted: #5b6472; --line: #e5e7eb; --teal: #044f60; --soft: #f4f8f9; }
    .page { padding: 24px 24px 64px; max-width: 1280px; }
    h1 { margin: 0 0 4px; font-size: 24px; }
    .sub { margin: 0 0 16px; opacity: .75; }
    .bar { display: flex; flex-wrap: wrap; gap: 10px; align-items: center; background: #fff; color: var(--ink); border: 1px solid var(--line); border-radius: 14px; padding: 12px; margin-bottom: 16px; }
    .search { flex: 1 1 220px; min-height: 40px; padding: 0 12px; border: 1px solid #cfd6dc; border-radius: 10px; font: inherit; font-size: 14px; }
    .date { display: flex; align-items: center; gap: 6px; font-size: 13px; color: var(--muted); font-weight: 600; }
    .date input { min-height: 40px; padding: 0 8px; border: 1px solid #cfd6dc; border-radius: 10px; font: inherit; font-size: 14px; color: var(--ink); }
    .quick, .chips { display: flex; gap: 4px; flex-wrap: wrap; }
    .quick button, .chips button { min-height: 36px; padding: 0 12px; border-radius: 999px; border: 1px solid var(--line); background: #fff; color: var(--ink); font: inherit; font-size: 13px; font-weight: 600; cursor: pointer; }
    .chips button.on { background: var(--teal); color: #fff; border-color: var(--teal); }
    button:focus-visible, a:focus-visible, input:focus-visible, tr:focus-visible { outline: 3px solid #9fd3dc; outline-offset: 1px; }
    .layout { display: grid; grid-template-columns: minmax(0, 1fr); gap: 16px; align-items: start; }
    .layout.with-panel { grid-template-columns: minmax(0, 1.4fr) minmax(0, 1fr); }
    .card { background: #fff; color: var(--ink); border: 1px solid var(--line); border-radius: 14px; min-width: 0; }
    .listhead { display: flex; justify-content: space-between; align-items: baseline; gap: 8px; padding: 14px 16px 6px; }
    .pad { padding: 8px 16px 16px; margin: 0; }
    .scroll { overflow-x: auto; }
    table { width: 100%; border-collapse: collapse; font-size: 14px; }
    th { text-align: left; font-size: 12px; color: var(--muted); font-weight: 600; padding: 8px; border-bottom: 1px solid var(--line); white-space: nowrap; }
    td { padding: 10px 8px; border-bottom: 1px dashed #eef0f2; vertical-align: middle; }
    tbody tr { cursor: pointer; }
    tbody tr:hover { background: var(--soft); }
    tbody tr.sel { background: #e6f1f3; }
    .nw { white-space: nowrap; }
    .muted { color: var(--muted); font-size: 12.5px; }
    .block { display: block; }
    .badge { margin-left: 6px; font-size: 11px; font-weight: 700; background: #e7f6ee; color: #1f6f43; border-radius: 999px; padding: 1px 7px; }
    .acts { text-align: right; white-space: nowrap; }
    .acts.left { text-align: left; margin: 4px 0 8px; }
    .btn { display: inline-flex; align-items: center; min-height: 36px; padding: 0 12px; border-radius: 9px; background: var(--teal); color: #fff; text-decoration: none; font-weight: 600; font-size: 13px; margin-left: 6px; border: 1px solid transparent; font-family: inherit; cursor: pointer; }
    .acts.left .btn { margin: 0 6px 0 0; }
    .btn.ghost { background: #fff; color: var(--teal); border-color: #b9cdd2; }
    .btn:disabled { opacity: .5; cursor: default; }
    .pager { display: flex; justify-content: center; align-items: center; gap: 12px; padding: 12px; }
    .panel { padding: 16px 18px; position: sticky; top: 16px; max-height: calc(100vh - 32px); overflow-y: auto; }
    .phead { display: flex; justify-content: space-between; gap: 8px; }
    .phead h2 { margin: 0; font-size: 18px; }
    .phead p { margin: 2px 0 0; }
    .x { border: 0; background: var(--soft); width: 36px; height: 36px; border-radius: 50%; cursor: pointer; font-size: 14px; flex: none; }
    h3 { font-size: 13px; color: var(--teal); margin: 16px 0 6px; }
    .orders { list-style: none; margin: 0; padding: 0; }
    .orders li { display: grid; grid-template-columns: minmax(0, 1.3fr) minmax(0, 1fr) minmax(0, 1fr) auto; gap: 8px; font-size: 13px; padding: 6px 0; border-bottom: 1px dashed #eef0f2; }
    .toggle { display: flex; align-items: center; gap: 6px; font-size: 13px; color: var(--muted); margin-bottom: 6px; cursor: pointer; }
    .day { margin-top: 10px; }
    .dayh { font-size: 12.5px; font-weight: 700; color: var(--ink); background: var(--soft); border-radius: 8px; padding: 4px 8px; }
    .tl { list-style: none; margin: 4px 0 0; padding: 0 0 0 10px; border-left: 2px solid var(--line); }
    .tl li { display: grid; grid-template-columns: 64px minmax(0, 1fr) auto; gap: 8px; font-size: 13px; padding: 4px 0 4px 8px; position: relative; }
    .tl li::before { content: ''; position: absolute; left: -15px; top: 10px; width: 8px; height: 8px; border-radius: 50%; background: #cfd6dc; }
    .tl li.key::before { background: var(--teal); }
    .tl li.key .what { font-weight: 700; }
    .t, .dev { color: var(--muted); white-space: nowrap; }
    .det { color: var(--muted); font-weight: 400; }
    .empty { color: var(--muted); font-size: 13.5px; }
    .link { background: none; border: 0; color: var(--teal); font: inherit; font-size: 13px; font-weight: 600; cursor: pointer; padding: 6px 0; }
    .err { color: #b42318; }
    .small { font-size: 12px; margin-top: 12px; }
    @media (max-width: 1100px) { .layout.with-panel { grid-template-columns: minmax(0, 1fr); } .panel { position: static; max-height: none; } }
    @media (max-width: 700px) { th:nth-child(3), td:nth-child(3), th:nth-child(5), td:nth-child(5) { display: none; } .acts .btn.ghost { display: none; } }
  `],
})
export class VisitorsPageComponent implements OnInit {
  readonly ranges = [{ label: 'Today', days: 1 }, { label: '7 days', days: 7 }, { label: '30 days', days: 30 }, { label: '90 days', days: 90 }];
  readonly filters = [
    { key: 'noorder', label: 'Didn’t order' },
    { key: 'all', label: 'All' },
    { key: 'ordered', label: 'Ordered' },
    { key: 'new', label: 'New sign-ups' },
  ];

  readonly q = signal('');
  readonly from = signal(this.isoDay(-29));
  readonly to = signal(this.isoDay(0));
  readonly filter = signal('noorder');
  readonly page = signal(1);
  readonly data = signal<VisitorPage | null>(null);
  readonly loading = signal(false);
  readonly error = signal('');
  readonly selected = signal<string | null>(null);
  readonly history = signal<History | null>(null);
  readonly historyLoading = signal(false);
  readonly allSteps = signal(false);
  readonly allOrders = signal(false);
  private timer: ReturnType<typeof setTimeout> | null = null;
  private readonly base = `${environment.apiBaseUrl}/api/admin/insights/visitors`;

  readonly pages = computed(() => {
    const d = this.data();
    return d ? Math.max(1, Math.ceil(d.total / d.pageSize)) : 1;
  });

  /** History grouped by IST calendar day; screen views hidden unless asked for. */
  readonly timeline = computed(() => {
    const h = this.history();
    if (!h) return [];
    const list = h.events.filter((e) => this.allSteps() || e.name !== 'screen_viewed');
    const days: { day: string; events: HistoryEvent[] }[] = [];
    for (const e of list) {
      const day = new Date(new Date(e.at).getTime() + 5.5 * 3600e3).toISOString().slice(0, 10);
      const last = days[days.length - 1];
      if (last && last.day === day) last.events.push(e);
      else days.push({ day, events: [e] });
    }
    return days;
  });

  constructor(private http: HttpClient, private route: ActivatedRoute, private router: Router) {}

  ngOnInit(): void {
    const qp = this.route.snapshot.queryParamMap;
    if (qp.get('filter')) this.filter.set(qp.get('filter')!);
    this.load();
    const id = qp.get('customer');
    if (id) this.open(id);
  }

  reload() { this.page.set(1); this.load(); }

  debounced() {
    if (this.timer) clearTimeout(this.timer);
    this.timer = setTimeout(() => this.reload(), 300);
  }

  quick(days: number) {
    this.from.set(this.isoDay(-(days - 1)));
    this.to.set(this.isoDay(0));
    this.reload();
  }

  go(p: number) { this.page.set(p); this.load(); }

  load() {
    this.loading.set(true);
    this.error.set('');
    const params = new HttpParams()
      .set('from', this.from()).set('to', this.to()).set('filter', this.filter())
      .set('q', this.q().trim()).set('page', String(this.page()));
    this.http.get<{ data: VisitorPage }>(this.base, { params }).subscribe({
      next: (r) => { this.data.set(r.data); this.loading.set(false); },
      error: () => { this.loading.set(false); this.error.set('Could not load visitors.'); },
    });
  }

  open(id: string) {
    this.selected.set(id);
    this.history.set(null);
    this.allOrders.set(false);
    this.historyLoading.set(true);
    this.router.navigate([], { queryParams: { customer: id }, queryParamsHandling: 'merge', replaceUrl: true });
    this.http.get<{ data: History }>(`${this.base}/${id}`).subscribe({
      next: (r) => { if (this.selected() === id) { this.history.set(r.data); this.historyLoading.set(false); } },
      error: () => { this.historyLoading.set(false); },
    });
  }

  close() {
    this.selected.set(null);
    this.history.set(null);
    this.router.navigate([], { queryParams: { customer: null }, queryParamsHandling: 'merge', replaceUrl: true });
  }

  label(name: string) { return LABELS[name] ?? name.replace(/_/g, ' ').replace(/^./, (c) => c.toUpperCase()); }
  pretty(status: string) { return status.replace(/([a-z])([A-Z])/g, '$1 $2').replace(/^(.)(.*)$/, (_, a, b) => a + b.toLowerCase()); }
  isKey(name: string) { return KEY_EVENTS.has(name); }
  device(p: string) { return p === 'ios' ? 'iPhone' : p === 'android' ? 'Android' : 'Web'; }

  wa(phone: string, name: string | null, ordered: boolean) {
    const digits = phone.replace(/\D/g, '');
    const to = digits.length === 10 ? '91' + digits : digits;
    const hi = name ? `Hi ${name.split(' ')[0]}` : 'Hi';
    const text = ordered
      ? `${hi}, this is Pezvo. Thanks for checking the app! Want us to schedule a pickup for you?`
      : `${hi}, welcome to Pezvo! Happy to help you book your first pickup. Free pickup and delivery, ready in 48 hours.`;
    return `https://wa.me/${to}?text=${encodeURIComponent(text)}`;
  }

  private isoDay(offset: number) {
    const ist = new Date(Date.now() + 5.5 * 3600e3 + offset * 86400e3);
    return ist.toISOString().slice(0, 10);
  }
}
