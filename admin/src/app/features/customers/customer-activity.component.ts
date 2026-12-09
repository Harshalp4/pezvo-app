import { Component, Input, OnChanges, computed, signal } from '@angular/core';
import { CommonModule, DatePipe } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { HttpClient } from '@angular/common/http';
import { environment } from '../../../environments/environment';

interface HistoryEvent { name: string; screen: string | null; platform: string; session: string | null; at: string; detail: string | null; }
interface Summary { firstSeen: string; lastSeen: string; visits: number; visits30: number; checkouts: number; searches: number; platforms: string[]; }
interface History { summary: Summary | null; events: HistoryEvent[]; }

/** What each tracked action means, in plain words. */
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

/**
 * A customer's app behaviour: how often they come, on what device, and a
 * day-by-day timeline of what they did. Used on the customer page.
 */
@Component({
  selector: 'app-customer-activity',
  standalone: true,
  imports: [CommonModule, FormsModule, DatePipe],
  template: `
    <section class="card act">
      <div class="head">
        <h2>App activity</h2>
        <label class="toggle"><input type="checkbox" [ngModel]="allSteps()" (ngModelChange)="allSteps.set($event)" /> Show every screen</label>
      </div>
      <p class="muted" *ngIf="loading()">Loading activity…</p>
      <p class="muted" *ngIf="!loading() && !data()?.summary">No app activity recorded yet. Activity shows once they use the app or web app while signed in.</p>

      <ng-container *ngIf="data()?.summary as s">
        <div class="stats">
          <div><span>First seen</span><b>{{ s.firstSeen | date: 'd MMM y' }}</b></div>
          <div><span>Last seen</span><b>{{ s.lastSeen | date: 'd MMM, h:mm a' }}</b></div>
          <div><span>Visits</span><b>{{ s.visits }}</b><small>{{ s.visits30 }} in last 30 days</small></div>
          <div><span>Reached checkout</span><b>{{ s.checkouts }}×</b></div>
          <div><span>Searches</span><b>{{ s.searches }}</b></div>
          <div><span>Devices</span><b>{{ devices(s.platforms) }}</b></div>
        </div>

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
        <p class="muted small">Latest 500 actions, newest first.</p>
      </ng-container>
    </section>
  `,
  styles: [`
    :host { display: block; --ink: #1f2937; --muted: #5b6472; --line: #e5e7eb; --teal: #044f60; --soft: #f4f8f9; }
    .card { background: #fff; color: var(--ink); border: 1px solid var(--line); border-radius: 14px; padding: 18px 20px; }
    .head { display: flex; justify-content: space-between; align-items: center; gap: 12px; flex-wrap: wrap; }
    h2 { margin: 0; font-size: 17px; }
    .toggle { display: flex; align-items: center; gap: 6px; font-size: 13px; color: var(--muted); cursor: pointer; }
    .stats { display: grid; grid-template-columns: repeat(auto-fit, minmax(140px, 1fr)); gap: 10px; margin: 14px 0 6px; }
    .stats div { background: var(--soft); border-radius: 10px; padding: 10px 12px; display: flex; flex-direction: column; gap: 2px; }
    .stats span { font-size: 12px; color: var(--muted); font-weight: 600; }
    .stats b { font-size: 16px; }
    .stats small { font-size: 12px; color: var(--muted); }
    .day { margin-top: 12px; }
    .dayh { font-size: 12.5px; font-weight: 700; background: var(--soft); border-radius: 8px; padding: 4px 8px; }
    .tl { list-style: none; margin: 4px 0 0; padding: 0 0 0 10px; border-left: 2px solid var(--line); }
    .tl li { display: grid; grid-template-columns: 70px minmax(0, 1fr) auto; gap: 8px; font-size: 13.5px; padding: 4px 0 4px 8px; position: relative; }
    .tl li::before { content: ''; position: absolute; left: -15px; top: 11px; width: 8px; height: 8px; border-radius: 50%; background: #cfd6dc; }
    .tl li.key::before { background: var(--teal); }
    .tl li.key .what { font-weight: 700; }
    .t, .dev { color: var(--muted); white-space: nowrap; }
    .det { color: var(--muted); font-weight: 400; }
    .muted { color: var(--muted); font-size: 13.5px; }
    .small { font-size: 12px; margin-top: 12px; }
  `],
})
export class CustomerActivityComponent implements OnChanges {
  @Input({ required: true }) userId = '';

  readonly data = signal<History | null>(null);
  readonly loading = signal(false);
  readonly allSteps = signal(false);

  readonly timeline = computed(() => {
    const h = this.data();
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

  constructor(private http: HttpClient) {}

  ngOnChanges(): void {
    if (!this.userId) return;
    this.loading.set(true);
    this.data.set(null);
    this.http.get<{ data: History }>(`${environment.apiBaseUrl}/api/admin/insights/visitors/${this.userId}`).subscribe({
      next: (r) => { this.data.set(r.data); this.loading.set(false); },
      error: () => this.loading.set(false),
    });
  }

  label(name: string) { return LABELS[name] ?? name.replace(/_/g, ' ').replace(/^./, (c) => c.toUpperCase()); }
  isKey(name: string) { return KEY_EVENTS.has(name); }
  device(p: string) { return p === 'ios' ? 'iPhone' : p === 'android' ? 'Android' : 'Web'; }
  devices(list: string[]) { return list.map((p) => this.device(p)).join(', ') || '–'; }
}
