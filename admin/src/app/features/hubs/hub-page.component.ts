import { Component, OnInit, inject, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { HttpClient } from '@angular/common/http';
import { ActivatedRoute, Router, RouterLink } from '@angular/router';
import { forkJoin } from 'rxjs';
import { environment } from '../../../environments/environment';
import { PermissionsService } from '../../core/permissions.service';
import { CustomersService } from '../customers/customers.service';
import { LeadsService } from '../leads/leads.service';
import { CouponsService } from '../coupons/coupons.service';
import { GiftCardsService } from '../gift-cards/gift-cards.service';
import { BannersService } from '../banners/banners.service';
import { OfferRibbonsService } from '../offer-ribbons/offer-ribbons.service';
import { MarketingService } from '../marketing/marketing.service';
import { ReviewsService } from '../reviews/reviews.service';
import { CatalogService } from '../catalog/catalog.service';
import { SlotsService } from '../slots/slots.service';
import { ZonesService } from '../catalog/zones.service';

type HubId = 'customers' | 'marketing' | 'catalog';

interface Tile {
  id: string;
  label: string;
  about: string;
  route: string;
  fragment?: string;
  perm?: string;
  icon: string;
}
interface TileGroup { title: string; about: string; tiles: Tile[]; }
interface Need { text: string; route: string; fragment?: string; action: string; }
interface Hub { title: string; sub: string; groups: TileGroup[]; search?: boolean; }

/** 24×24 outline icons (same style as the left menu). */
const ICONS: Record<string, string> = {
  users: 'M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2 M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8z M22 21v-2a4 4 0 0 0-3-3.9 M16 3.1a4 4 0 0 1 0 7.8',
  phone: 'M22 16.9v3a2 2 0 0 1-2.2 2 19.8 19.8 0 0 1-8.6-3.1 19.5 19.5 0 0 1-6-6A19.8 19.8 0 0 1 2.1 4.2 2 2 0 0 1 4.1 2h3a2 2 0 0 1 2 1.7c.1.9.4 1.8.7 2.7a2 2 0 0 1-.5 2.1L8 9.8a16 16 0 0 0 6 6l1.3-1.3a2 2 0 0 1 2.1-.4c.9.3 1.8.6 2.7.7a2 2 0 0 1 1.7 2z',
  check: 'M22 11.1V12a10 10 0 1 1-5.9-9.1 M22 4L12 14l-3-3',
  insights: 'M3 3v18h18 M7 15l4-4 3 3 5-6',
  eye: 'M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6z',
  flask: 'M9 2h6 M10 2v6L4 20a1 1 0 0 0 .9 1.5h14.2A1 1 0 0 0 20 20L14 8V2 M7 15h10',
  pie: 'M21.2 15.9A10 10 0 1 1 8 2.8 M22 12A10 10 0 0 0 12 2v10z',
  link: 'M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.7 1.7 M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.7-1.7',
  share: 'M18 8a3 3 0 1 0 0-6 3 3 0 0 0 0 6z M6 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6z M18 22a3 3 0 1 0 0-6 3 3 0 0 0 0 6z M8.6 13.5l6.8 4 M15.4 6.5l-6.8 4',
  ticket: 'M3 9a3 3 0 0 1 0 6v4h18v-4a3 3 0 0 1 0-6V5H3z M13 5v14',
  gift: 'M20 12v10H4V12 M2 7h20v5H2z M12 22V7 M12 7H7.5a2.5 2.5 0 0 1 0-5C11 2 12 7 12 7z M12 7h4.5a2.5 2.5 0 0 0 0-5C13 2 12 7 12 7z',
  wallet: 'M21 12V7H5a2 2 0 0 1 0-4h14v4 M3 5v14a2 2 0 0 0 2 2h16v-5 M18 12a2 2 0 0 0 0 4h4v-4z',
  image: 'M3 3h18v18H3z M9 10a2 2 0 1 0 0-4 2 2 0 0 0 0 4z M21 15l-5-5L5 21',
  flag: 'M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1z M4 22v-7',
  message: 'M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z',
  megaphone: 'M3 11l18-5v12L3 14v-3z M11.6 16.8a3 3 0 1 1-5.8-1.6',
  star: 'M12 2l3.1 6.3 6.9 1-5 4.9 1.2 6.8L12 17.8 5.8 21l1.2-6.8-5-4.9 6.9-1z',
  sparkle: 'M12 3l1.9 5.8L20 10l-6.1 1.2L12 17l-1.9-5.8L4 10l6.1-1.2z M19 17l.8 2.2L22 20l-2.2.8L19 23l-.8-2.2L16 20l2.2-.8z',
  shirt: 'M20.4 6.6L16 4a4 4 0 0 1-8 0L3.6 6.6a1 1 0 0 0-.5 1.2l1.2 3.6a1 1 0 0 0 1.2.6L7 11.5V20a1 1 0 0 0 1 1h8a1 1 0 0 0 1-1v-8.5l1.5.5a1 1 0 0 0 1.2-.6l1.2-3.6a1 1 0 0 0-.5-1.2z',
  tag: 'M20.6 13.4l-7.2 7.2a2 2 0 0 1-2.8 0L2 12V2h10l8.6 8.6a2 2 0 0 1 0 2.8z M7 7h.01',
  file: 'M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z M14 2v6h6 M16 13H8 M16 17H8',
  clock: 'M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20z M12 6v6l4 2',
  pin: 'M20 10c0 6-8 12-8 12s-8-6-8-12a8 8 0 0 1 16 0z M12 13a3 3 0 1 0 0-6 3 3 0 0 0 0 6z',
  truck: 'M1 3h15v13H1z M16 8h4l3 3v5h-7z M5.5 21a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5z M18.5 21a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5z',
  search: 'M11 19a8 8 0 1 0 0-16 8 8 0 0 0 0 16z M21 21l-4.3-4.3',
};

const HUBS: Record<HubId, Hub> = {
  customers: {
    title: 'Customers',
    sub: 'Find a customer, call back enquiries and check referrals.',
    search: true,
    groups: [
      {
        title: 'People', about: 'Who orders and who asked to be called',
        tiles: [
          { id: 'list', label: 'Customer list', about: 'Every signed-up customer, Pezvo Cash, history', route: '/customers', perm: 'customers.view', icon: 'users' },
          { id: 'leads', label: 'Website enquiries', about: 'Callbacks asked on the website', route: '/leads', perm: 'customers.view', icon: 'phone' },
          { id: 'referrals', label: 'Referrals to check', about: 'Approve referral rewards (top of the customer list)', route: '/customers', perm: 'customers.view', icon: 'check' },
        ],
      },
      {
        title: 'Understand', about: 'Where people drop off and who is testing',
        tiles: [
          { id: 'insights', label: 'Customer insights', about: 'Drop-offs and who to call back', route: '/insights', perm: 'customers.view', icon: 'insights' },
          { id: 'visitors', label: 'App visitors', about: 'Who opened the app', route: '/visitors', perm: 'customers.view', icon: 'eye' },
          { id: 'test', label: 'Test customers', about: 'Test phone numbers live in Settings › Ops app & alarms. Mark one customer on their page.', route: '/settings/ops', fragment: 'alarms--test-orders', perm: 'settings.manage|alarms.settings', icon: 'flask' },
        ],
      },
    ],
  },
  marketing: {
    title: 'Marketing & offers',
    sub: 'Where customers come from, discounts, what they see and messages.',
    groups: [
      {
        title: 'Where customers come from', about: 'Sources, tracked links and referrals',
        tiles: [
          { id: 'sources', label: 'Marketing sources', about: 'Which ads, salespeople and posters bring customers', route: '/marketing/sources', perm: 'marketing.view', icon: 'pie' },
          { id: 'channels', label: 'Channels, links & QR', about: 'Tracked links, QR codes and spend per channel', route: '/marketing/channels', perm: 'marketing.view', icon: 'link' },
          { id: 'refer', label: 'Refer & Earn insights', about: 'Referral signups and Pezvo Cash paid (on the Sources page)', route: '/marketing/sources', perm: 'marketing.view', icon: 'share' },
        ],
      },
      {
        title: 'Discounts', about: 'Codes and rewards that lower the bill',
        tiles: [
          { id: 'coupons', label: 'Coupons', about: 'Discount codes', route: '/coupons', perm: 'coupons.view', icon: 'ticket' },
          { id: 'gift', label: 'Gift cards', about: 'Codes that add Pezvo Cash', route: '/gift-cards', perm: 'coupons.view', icon: 'gift' },
          { id: 'rewards', label: 'Rewards settings', about: 'Cashback, refer & earn, games (Settings › Rewards & wallet)', route: '/settings/rewards', perm: 'settings.manage', icon: 'wallet' },
        ],
      },
      {
        title: 'What customers see', about: 'Images and offers in the app and website',
        tiles: [
          { id: 'banners', label: 'Banners', about: 'Big images in the app and website', route: '/banners', perm: 'banners.view', icon: 'image' },
          { id: 'ribbons', label: 'Offer ribbon', about: 'Thin offer bar in the app', route: '/offer-ribbons', perm: 'banners.view', icon: 'flag' },
          { id: 'reviews', label: 'Customer reviews', about: 'Real customer reviews shown on pezvo.in', route: '/reviews', perm: 'marketing.view', icon: 'star' },
          { id: 'welcome', label: 'Welcome popup', about: 'Popup shown to new visitors', route: '/welcome-popup', perm: 'marketing.manage', icon: 'message' },
        ],
      },
      {
        title: 'Messages', about: 'Reach every customer at once',
        tiles: [
          { id: 'broadcast', label: 'Send notification', about: 'Message every customer at once', route: '/broadcast', perm: 'marketing.manage', icon: 'megaphone' },
          { id: 'festival', label: 'Festival mode', about: 'Festival look and ribbon on the website (Settings › Offers & festivals)', route: '/settings/offers', fragment: 'festival', perm: 'settings.manage', icon: 'sparkle' },
        ],
      },
    ],
  },
  catalog: {
    title: 'Services & prices',
    sub: 'What we clean, what it costs, and when and where we pick up.',
    groups: [
      {
        title: 'What we clean', about: 'Services, items and prices',
        tiles: [
          { id: 'services', label: 'Services & items', about: 'Services, garments, care levels', route: '/catalog', perm: 'settings.manage', icon: 'shirt' },
          { id: 'prices', label: 'Prices', about: 'Price per item for each service', route: '/catalog/pricing', perm: 'settings.manage', icon: 'tag' },
          { id: 'care', label: 'Care terms', about: 'Care terms customers accept', route: '/care-terms', perm: 'marketing.manage', icon: 'file' },
        ],
      },
      {
        title: 'When & where', about: 'Pickup times, areas and delivery',
        tiles: [
          { id: 'slots', label: 'Pickup slots', about: 'Pickup times customers pick', route: '/slots', perm: 'slots.view', icon: 'clock' },
          { id: 'zones', label: 'Service areas', about: 'Pincodes and areas we serve', route: '/service-zones', perm: 'zones.view', icon: 'pin' },
          { id: 'delivery', label: 'Delivery & charges', about: 'Delivery times, urgent pickup, minimum order (Settings › Orders & delivery)', route: '/settings/orders', perm: 'settings.manage', icon: 'truck' },
        ],
      },
    ],
  },
};

/**
 * Front door for a menu area: tiles to each page with live numbers from the
 * existing list endpoints, plus a short "Needs you" list. A number only shows
 * when it actually loaded; nothing is estimated.
 */
@Component({
  selector: 'app-hub-page',
  standalone: true,
  imports: [CommonModule, FormsModule, RouterLink],
  template: `
    <div class="page">
      <header class="top">
        <h1>{{ hub.title }}</h1>
        <p class="sub">{{ hub.sub }}</p>
      </header>

      <form class="bigsearch" role="search" *ngIf="hub.search && perms.has('customers.view')" (ngSubmit)="find()">
        <svg viewBox="0 0 24 24" aria-hidden="true"><path [attr.d]="icons['search']"></path></svg>
        <input type="search" name="q" [(ngModel)]="q" placeholder="Find a customer by name, phone or email, or an order number (PZV-…)"
          aria-label="Find a customer or order" />
        <button type="submit" class="btn primary" [disabled]="!q.trim()">Find</button>
      </form>

      <div class="layout">
        <div class="groups">
          <section class="group" *ngFor="let g of groups" [attr.aria-labelledby]="'g-' + g.title">
            <h2 [id]="'g-' + g.title">{{ g.title }}</h2>
            <p class="gabout">{{ g.about }}</p>
            <ul class="tiles">
              <li *ngFor="let t of g.tiles">
                <a class="tile" [routerLink]="t.route" [fragment]="t.fragment">
                  <span class="ico"><svg viewBox="0 0 24 24" aria-hidden="true"><path [attr.d]="icons[t.icon]"></path></svg></span>
                  <span class="txt">
                    <span class="name">{{ t.label }}</span>
                    <span class="about">{{ t.about }}</span>
                  </span>
                  <span class="count" *ngIf="counts()[t.id] as c" [class.hot]="hot()[t.id]">{{ c }}</span>
                </a>
              </li>
            </ul>
          </section>
        </div>

        <aside class="needs" aria-labelledby="needs-h" *ngIf="needsLoaded() || needs().length">
          <h2 id="needs-h">Needs you today</h2>
          <ul *ngIf="needs().length; else calm">
            <li *ngFor="let n of needs()">
              <span>{{ n.text }}</span>
              <a [routerLink]="n.route" [fragment]="n.fragment">{{ n.action }} →</a>
            </li>
          </ul>
          <ng-template #calm><p class="calm">Nothing waiting right now.</p></ng-template>
        </aside>
      </div>
    </div>
  `,
  styles: [`
    :host { display: block; }
    .page { padding: 24px; max-width: 1240px; color: var(--text); }
    h1 { margin: 0 0 4px; font-size: 24px; color: var(--text-strong); }
    .sub { margin: 0 0 18px; color: var(--text-muted); }
    svg { width: 20px; height: 20px; fill: none; stroke: currentColor; stroke-width: 1.8; stroke-linecap: round; stroke-linejoin: round; flex: none; }
    .bigsearch { display: flex; align-items: center; gap: 10px; max-width: 760px; min-height: 54px; margin-bottom: 22px; padding: 0 8px 0 14px; background: var(--input-bg); border: 1px solid var(--border-strong); border-radius: 14px; color: var(--text-muted); }
    .bigsearch:focus-within { outline: 3px solid var(--accent); outline-offset: 1px; }
    .bigsearch input { flex: 1; border: 0; outline: 0; background: transparent; color: var(--text); font: inherit; font-size: 15px; min-height: 40px; min-width: 0; }
    .btn { min-height: 40px; padding: 0 16px; border-radius: 10px; font: inherit; font-weight: 600; cursor: pointer; border: 1px solid transparent; }
    .btn.primary { background: var(--brand); color: #fff; }
    .btn:disabled { opacity: .5; cursor: default; }
    .btn:focus-visible { outline: 3px solid var(--accent); outline-offset: 2px; }
    .layout { display: grid; grid-template-columns: minmax(0, 1fr) 300px; gap: 24px; align-items: start; }
    .group { margin-bottom: 22px; }
    .group h2 { margin: 0; font-size: 12px; text-transform: uppercase; letter-spacing: .07em; color: var(--text-dim); }
    .gabout { margin: 2px 0 10px; font-size: 13px; color: var(--text-muted); }
    .tiles { list-style: none; margin: 0; padding: 0; display: grid; grid-template-columns: repeat(auto-fill, minmax(250px, 1fr)); gap: 12px; }
    .tile { display: flex; align-items: flex-start; gap: 12px; height: 100%; padding: 14px 16px; background: var(--surface); border: 1px solid var(--border); border-radius: 14px; text-decoration: none; color: var(--text); transition: border-color .15s, transform .15s; }
    .tile:hover { border-color: var(--accent); transform: translateY(-1px); }
    .tile:focus-visible { outline: 3px solid var(--accent); outline-offset: 2px; }
    .ico { width: 38px; height: 38px; border-radius: 10px; display: grid; place-items: center; background: rgba(var(--accent-rgb), .14); color: var(--accent-text); flex: none; }
    .txt { display: flex; flex-direction: column; gap: 2px; flex: 1; min-width: 0; }
    .name { font-weight: 700; color: var(--text-strong); }
    .about { font-size: 12.5px; color: var(--text-muted); line-height: 1.4; }
    .count { flex: none; font-size: 12px; font-weight: 700; padding: 2px 9px; border-radius: 999px; background: rgba(var(--line-rgb), .14); color: var(--text-soft); white-space: nowrap; }
    .count.hot { background: rgba(245, 158, 11, .18); color: var(--warn-text); }
    .needs { position: sticky; top: 16px; background: var(--surface); border: 1px solid var(--border); border-radius: 14px; padding: 16px 18px; }
    .needs h2 { margin: 0 0 10px; font-size: 15px; color: var(--text-strong); }
    .needs ul { list-style: none; margin: 0; padding: 0; display: grid; gap: 10px; }
    .needs li { display: flex; flex-direction: column; gap: 2px; padding-bottom: 10px; border-bottom: 1px solid var(--border); font-size: 13.5px; }
    .needs li:last-child { border-bottom: 0; padding-bottom: 0; }
    .needs a { font-weight: 700; color: var(--accent-text); text-decoration: none; font-size: 13px; }
    .needs a:focus-visible { outline: 3px solid var(--accent); outline-offset: 2px; }
    .calm { margin: 0; color: var(--text-muted); font-size: 13.5px; }
    @media (max-width: 960px) { .layout { grid-template-columns: 1fr; } .needs { position: static; } }
    @media (max-width: 600px) { .page { padding: 16px 14px; } }
    @media (prefers-reduced-motion: reduce) { .tile { transition: none; } }
  `],
})
export class HubPageComponent implements OnInit {
  readonly icons = ICONS;
  readonly perms = inject(PermissionsService);
  private route = inject(ActivatedRoute);
  private router = inject(Router);
  private http = inject(HttpClient);
  private customers = inject(CustomersService);
  private leads = inject(LeadsService);
  private coupons = inject(CouponsService);
  private giftCards = inject(GiftCardsService);
  private banners = inject(BannersService);
  private ribbons = inject(OfferRibbonsService);
  private marketing = inject(MarketingService);
  private reviews = inject(ReviewsService);
  private catalog = inject(CatalogService);
  private slots = inject(SlotsService);
  private zones = inject(ZonesService);

  readonly id: HubId = this.route.snapshot.data['hub'];
  readonly hub: Hub = HUBS[this.id];
  /** Groups with only the tiles this person may open. */
  readonly groups: TileGroup[] = this.hub.groups
    .map((g) => ({ ...g, tiles: g.tiles.filter((t) => this.perms.has(t.perm)) }))
    .filter((g) => g.tiles.length > 0);

  readonly counts = signal<Record<string, string>>({});
  readonly hot = signal<Record<string, boolean>>({});
  readonly needs = signal<Need[]>([]);
  readonly needsLoaded = signal(false);
  q = '';

  ngOnInit(): void {
    if (this.id === 'customers') this.loadCustomers();
    else if (this.id === 'marketing') this.loadMarketing();
    else this.loadCatalog();
  }

  private can(tileId: string): boolean {
    return this.groups.some((g) => g.tiles.some((t) => t.id === tileId));
  }
  private count(id: string, text: string, hot = false): void {
    this.counts.update((c) => ({ ...c, [id]: text }));
    if (hot) this.hot.update((h) => ({ ...h, [id]: true }));
  }
  private need(n: Need): void { this.needs.update((list) => [...list, n]); }
  private plural(n: number, one: string, many = one + 's'): string { return `${n.toLocaleString('en-IN')} ${n === 1 ? one : many}`; }
  /** Runs the loaders; "Needs you" shows once they have all answered. */
  private settle(pending: number): () => void {
    let left = pending;
    if (left === 0) this.needsLoaded.set(true);
    return () => { if (--left <= 0) this.needsLoaded.set(true); };
  }

  // ── Customers ───────────────────────────────────────────────────────────
  private loadCustomers(): void {
    if (!this.perms.has('customers.view')) { this.needsLoaded.set(true); return; }
    const done = this.settle(3);
    this.customers.list({ page: 1, pageSize: 1 }).subscribe({
      next: (r) => this.count('list', this.plural(r.totalCount, 'customer')),
      error: () => {},
    });
    this.leads.list({ status: 'New', page: 1, pageSize: 1 }).subscribe({
      next: (r) => {
        this.count('leads', `${r.total.toLocaleString('en-IN')} new`, r.total > 0);
        if (r.total > 0) this.need({ text: `${this.plural(r.total, 'enquiry', 'enquiries')} to call back`, route: '/leads', action: 'Call back' });
        done();
      },
      error: done,
    });
    this.customers.referralChecksCount().subscribe({
      next: (n) => {
        this.count('referrals', `${n.toLocaleString('en-IN')} waiting`, n > 0);
        if (n > 0) this.need({ text: `${this.plural(n, 'referral')} to check before paying`, route: '/customers', action: 'Check referrals' });
        done();
      },
      error: done,
    });
    // People who reached checkout today but did not order (Customer insights).
    this.http.get<{ data: { callBack: unknown[] } }>(`${environment.apiBaseUrl}/api/admin/insights?days=1`).subscribe({
      next: (r) => {
        const n = r.data?.callBack?.length ?? 0;
        if (n > 0) this.need({ text: `${this.plural(n, 'person', 'people')} stopped at checkout today`, route: '/insights', action: 'See who to call' });
        done();
      },
      error: done,
    });
  }

  /** Order numbers (PZV-…) open Scan lookup; anything else searches customers. */
  find(): void {
    const q = this.q.trim();
    if (!q) return;
    if (/^pzv-?\d/i.test(q) || /^\d{8}-\d{3,}$/.test(q)) {
      const code = q.toUpperCase().startsWith('PZV') ? q.toUpperCase() : `PZV-${q}`;
      this.router.navigate(['/lookup'], { queryParams: { code } });
    } else {
      this.router.navigate(['/customers'], { queryParams: { search: q } });
    }
  }

  // ── Marketing ───────────────────────────────────────────────────────────
  private loadMarketing(): void {
    const now = Date.now();
    const week = now + 7 * 864e5;
    const jobs: (() => void)[] = [];
    if (this.can('channels')) jobs.push(() => this.marketing.channels().subscribe({
      next: (list) => {
        const active = list.filter((c) => c.isActive).length;
        this.count('channels', `${active.toLocaleString('en-IN')} active`);
        if (list.length === 0) this.need({ text: 'No marketing channels yet, so you can’t see which links and posters work.', route: '/marketing/channels', action: 'Create your first channel' });
        done();
      },
      error: () => done(),
    }));
    if (this.can('coupons')) jobs.push(() => this.coupons.list().subscribe({
      next: (list) => {
        const live = list.filter((c) => c.isActive && new Date(c.expiresAt).getTime() > now && (!c.startsAt || new Date(c.startsAt).getTime() <= now));
        this.count('coupons', `${live.length.toLocaleString('en-IN')} active`);
        const ending = live.filter((c) => new Date(c.expiresAt).getTime() <= week && !c.isHidden);
        if (ending.length) this.need({ text: `${this.plural(ending.length, 'coupon')} end this week (${ending.slice(0, 3).map((c) => c.code).join(', ')}${ending.length > 3 ? '…' : ''})`, route: '/coupons', action: 'Review coupons' });
        done();
      },
      error: () => done(),
    }));
    if (this.can('gift')) jobs.push(() => this.giftCards.list().subscribe({
      next: (list) => {
        const ready = list.filter((g) => g.isActive && !g.redeemedAt && (!g.expiresAt || new Date(g.expiresAt).getTime() > now)).length;
        this.count('gift', `${ready.toLocaleString('en-IN')} unused`);
        done();
      },
      error: () => done(),
    }));
    if (this.can('banners')) jobs.push(() => this.banners.list().subscribe({
      next: (list) => {
        this.count('banners', `${list.filter((b) => b.status === 'live').length.toLocaleString('en-IN')} live`);
        const open = list.filter((b) => (b.status === 'live' || b.status === 'scheduled') && !b.endDate);
        if (open.length) this.need({ text: `${this.plural(open.length, 'banner')} live with no end date`, route: '/banners', action: 'Set end dates' });
        done();
      },
      error: () => done(),
    }));
    if (this.can('ribbons')) jobs.push(() => this.ribbons.list().subscribe({
      next: (list) => { this.count('ribbons', `${list.filter((r) => r.status === 'live').length.toLocaleString('en-IN')} live`); done(); },
      error: () => done(),
    }));
    if (this.can('reviews')) jobs.push(() => this.reviews.list().subscribe({
      next: (list) => { this.count('reviews', `${list.filter((r) => r.isPublished).length.toLocaleString('en-IN')} published`); done(); },
      error: () => done(),
    }));
    const done = this.settle(jobs.length);
    jobs.forEach((j) => j());
  }

  // ── Services & prices ───────────────────────────────────────────────────
  private loadCatalog(): void {
    const jobs: (() => void)[] = [];
    if (this.can('services')) jobs.push(() => forkJoin([this.catalog.listServices(), this.catalog.listGarments()]).subscribe({
      next: ([services, garments]) => {
        const active = services.filter((s) => s.isActive);
        this.count('services', this.plural(active.length, 'service'));
        const byId = new Map(active.map((s) => [s.id, s] as const));
        const inUse = garments.filter((g) => byId.has(g.serviceId));
        this.count('prices', this.plural(inUse.length, 'item'));
        const noPrice = inUse.filter((g) => !((g.priceOverride ?? byId.get(g.serviceId)!.pricePerPiece) > 0));
        if (noPrice.length) {
          this.count('prices', `${noPrice.length.toLocaleString('en-IN')} with no price`, true);
          this.need({ text: `${this.plural(noPrice.length, 'item')} with no price (${noPrice.slice(0, 3).map((g) => g.name).join(', ')}${noPrice.length > 3 ? '…' : ''})`, route: '/catalog/pricing', action: 'Set prices' });
        }
        done();
      },
      error: () => done(),
    }));
    if (this.can('slots')) jobs.push(() => this.slots.list().subscribe({
      next: (list) => { this.count('slots', `${list.filter((s) => s.isActive).length.toLocaleString('en-IN')} active`); done(); },
      error: () => done(),
    }));
    if (this.can('zones')) jobs.push(() => this.zones.list().subscribe({
      next: (list) => { this.count('zones', `${list.filter((z) => z.isActive).length.toLocaleString('en-IN')} active`); done(); },
      error: () => done(),
    }));
    const done = this.settle(jobs.length);
    jobs.forEach((j) => j());
  }
}
