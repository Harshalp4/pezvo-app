import { Component, DestroyRef, ElementRef, OnInit, ViewChild, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { filter } from 'rxjs';
import { CommonModule } from '@angular/common';
import { NavigationEnd, RouterLink, RouterOutlet, Router } from '@angular/router';
import { AuthService } from '../../core/auth.service';
import { PermissionsService } from '../../core/permissions.service';
import { NewLeadNotifierService } from '../../core/new-lead-notifier.service';
import { ThemeChoice, ThemeService } from '../../core/theme.service';
import { ReferralCheckCountService } from '../customers/referral-check-count.service';

interface NavItem {
  label: string;
  icon: string;
  route: string;
  section: string;
  perm?: string; // permission key required to see this item
  hint?: string; // what the page is for (tooltip)
  also?: string[]; // other pages that highlight this item (Users & roles → /roles)
}

@Component({
  selector: 'app-shell',
  standalone: true,
  imports: [CommonModule, RouterOutlet, RouterLink],
  templateUrl: './shell.component.html',
  styleUrl: './shell.component.scss',
})
export class ShellComponent implements OnInit {
  // Grouped by the job you're doing, most-used first. Each item has a
  // one-line "what is this for" hint, and each group a short purpose line.
  readonly nav: NavItem[] = [
    { section: 'Daily work', label: 'Dashboard', icon: 'dashboard', route: '/dashboard', perm: 'dashboard.view', hint: 'Today at a glance' },
    { section: 'Daily work', label: 'Orders', icon: 'orders', route: '/orders', perm: 'orders.view', hint: 'Find and update orders' },
    { section: 'Daily work', label: 'Scan lookup', icon: 'scan', route: '/lookup', perm: 'orders.view', hint: 'Scan a tag or order no.' },
    { section: 'Daily work', label: 'New order', icon: 'plus', route: '/new-order', perm: 'orders.create', hint: 'Phone or walk-in' },
    { section: 'Daily work', label: 'Shop work', icon: 'store', route: '/facility', perm: 'facility.desk', hint: 'Receive, clean, pack' },
    { section: 'Daily work', label: 'Old orders', icon: 'archive', route: '/old-orders', perm: 'orders.create', hint: 'From before the app' },
    { section: 'Customers', label: 'Customers home', icon: 'home', route: '/hub/customers', perm: 'customers.view', hint: 'Search, to-dos, all tools' },
    { section: 'Customers', label: 'Customer list', icon: 'users', route: '/customers', perm: 'customers.view', hint: 'Pezvo Cash, history, referrals' },
    { section: 'Customers', label: 'Website enquiries', icon: 'phone', route: '/leads', perm: 'customers.view', hint: 'Callback requests' },
    { section: 'Customers', label: 'Customer insights', icon: 'insights', route: '/insights', perm: 'customers.view', hint: 'Drop-offs, who to call' },
    { section: 'Customers', label: 'App visitors', icon: 'eye', route: '/visitors', perm: 'customers.view', hint: 'Who opened the app' },
    { section: 'Team', label: 'Riders', icon: 'rider', route: '/riders', perm: 'riders.view', hint: 'Status and earnings' },
    { section: 'Team', label: 'Staff & logins', icon: 'user', route: '/staff', perm: 'staff.view', hint: 'Ops app logins' },
    { section: 'Catalog', label: 'Catalog home', icon: 'home', route: '/hub/services', perm: 'settings.manage|slots.view|zones.view|marketing.manage', hint: 'Services & prices overview' },
    { section: 'Catalog', label: 'Services & items', icon: 'shirt', route: '/catalog', perm: 'settings.manage', hint: 'Garments, care levels' },
    { section: 'Catalog', label: 'Prices', icon: 'tag', route: '/catalog/pricing', perm: 'settings.manage', hint: 'Price per item' },
    { section: 'Catalog', label: 'Pickup slots', icon: 'clock', route: '/slots', perm: 'slots.view', hint: 'Pickup times' },
    { section: 'Catalog', label: 'Service areas', icon: 'pin', route: '/service-zones', perm: 'zones.view', hint: 'Pincodes we serve' },
    { section: 'Catalog', label: 'Care terms', icon: 'file', route: '/care-terms', perm: 'marketing.manage', hint: 'Terms customers accept' },
    { section: 'Marketing', label: 'Marketing home', icon: 'home', route: '/hub/marketing', perm: 'marketing.view|coupons.view|banners.view|marketing.manage|settings.manage', hint: 'Offers overview, to-dos' },
    { section: 'Marketing', label: 'Sources', icon: 'pie', route: '/marketing/sources', perm: 'marketing.view', hint: 'Where customers come from' },
    { section: 'Marketing', label: 'Channels', icon: 'link', route: '/marketing/channels', perm: 'marketing.view', hint: 'Links, QR codes, spend' },
    { section: 'Marketing', label: 'Coupons', icon: 'ticket', route: '/coupons', perm: 'coupons.view', hint: 'Discount codes' },
    { section: 'Marketing', label: 'Price offers', icon: 'ticket', route: '/price-offers', perm: 'coupons.view', hint: 'Crossed prices: 25% off until a date' },
    { section: 'Marketing', label: 'Gift cards', icon: 'gift', route: '/gift-cards', perm: 'coupons.view', hint: 'Codes that add Pezvo Cash' },
    { section: 'Marketing', label: 'Banners', icon: 'image', route: '/banners', perm: 'banners.view', hint: 'App and website images' },
    { section: 'Marketing', label: 'Offer ribbons', icon: 'flag', route: '/offer-ribbons', perm: 'banners.view', hint: 'Thin offer bar' },
    { section: 'Marketing', label: 'Customer reviews', icon: 'star', route: '/reviews', perm: 'marketing.view', hint: 'Real reviews on pezvo.in' },
    { section: 'Marketing', label: 'Welcome popup', icon: 'message', route: '/welcome-popup', perm: 'marketing.manage', hint: 'For new visitors' },
    { section: 'Marketing', label: 'Send notification', icon: 'megaphone', route: '/broadcast', perm: 'marketing.manage', hint: 'Message everyone' },
    { section: 'Money', label: 'Profit', icon: 'trend', route: '/finance/pnl', perm: 'finance.view', hint: 'Revenue and costs' },
    { section: 'Money', label: 'Expenses', icon: 'receipt', route: '/finance/expenses', perm: 'finance.view', hint: 'Record expenses' },
    { section: 'Money', label: 'Payouts', icon: 'wallet', route: '/finance/payouts', perm: 'finance.view', hint: 'Rider and staff pay' },
    { section: 'Admin', label: 'Settings', icon: 'sliders', route: '/settings', perm: 'settings.manage|alarms.settings', hint: 'All app options' },
    { section: 'Admin', label: 'Users & roles', icon: 'key', route: '/users', also: ['/roles'], perm: 'roles.manage', hint: 'Admin logins and access' },
    { section: 'Admin', label: 'Error log', icon: 'bug', route: '/error-logs', perm: 'settings.manage', hint: 'App crashes' },
  ];

  /** Menu groups in order, each with a short "what's inside" line. */
  readonly sections: { name: string; about: string }[] = [
    { name: 'Daily work', about: 'Today’s orders' },
    { name: 'Customers', about: 'People and enquiries' },
    { name: 'Team', about: 'Riders and staff' },
    { name: 'Catalog', about: 'Services & prices' },
    { name: 'Marketing', about: 'Offers and sources' },
    { name: 'Money', about: 'Profit and pay' },
    { name: 'Admin', about: 'Settings and access' },
  ];

  /** Screen colour choices shown above Sign out. */
  readonly themes: { value: ThemeChoice; label: string; title: string }[] = [
    { value: 'dark', label: 'Dark', title: 'Dark screen' },
    { value: 'light', label: 'Light', title: 'Light screen' },
    { value: 'system', label: 'System', title: 'Follow this device’s light or dark setting' },
  ];

  /** Groups the person folded away (remembered on this device). */
  private readonly collapsed = signal<Set<string>>(this.loadCollapsed());

  /** 24×24 stroke icons (Lucide-style outlines), one path each. */
  readonly icons: Record<string, string> = {
    insights: 'M3 3v18h18 M7 15l4-4 3 3 5-6',
    pie: 'M21.2 15.9A10 10 0 1 1 8 2.8 M22 12A10 10 0 0 0 12 2v10z',
    link: 'M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.7 1.7 M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.7-1.7',
    eye: 'M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6z',
    home: 'M3 10l9-7 9 7v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z M9 22V12h6v10',
    dashboard: 'M3 3h7v7H3z M14 3h7v7h-7z M14 14h7v7h-7z M3 14h7v7H3z',
    orders: 'M21 8l-9-5-9 5v8l9 5 9-5z M3 8l9 5 9-5 M12 13v8',
    plus: 'M12 5v14 M5 12h14',
    scan: 'M3 7V5a2 2 0 0 1 2-2h2 M17 3h2a2 2 0 0 1 2 2v2 M21 17v2a2 2 0 0 1-2 2h-2 M7 21H5a2 2 0 0 1-2-2v-2 M7 8v8 M11 8v8 M14 8v8 M17 8v8',
    store: 'M3 9l1.5-5h15L21 9 M3 9h18v11H3z M9 20v-6h6v6',
    phone: 'M22 16.9v3a2 2 0 0 1-2.2 2 19.8 19.8 0 0 1-8.6-3.1 19.5 19.5 0 0 1-6-6A19.8 19.8 0 0 1 2.1 4.2 2 2 0 0 1 4.1 2h3a2 2 0 0 1 2 1.7c.1.9.4 1.8.7 2.7a2 2 0 0 1-.5 2.1L8 9.8a16 16 0 0 0 6 6l1.3-1.3a2 2 0 0 1 2.1-.4c.9.3 1.8.6 2.7.7a2 2 0 0 1 1.7 2z',
    archive: 'M3 4h18v4H3z M5 8v12h14V8 M10 12h4',
    users: 'M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2 M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8z M22 21v-2a4 4 0 0 0-3-3.9 M16 3.1a4 4 0 0 1 0 7.8',
    rider: 'M5.5 20a3 3 0 1 0 0-6 3 3 0 0 0 0 6z M18.5 20a3 3 0 1 0 0-6 3 3 0 0 0 0 6z M5.5 17l3.5-6h5l4.5 6 M14 11l1.5-5H18 M9 11L7.5 8H5',
    user: 'M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2 M12 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8z',
    shirt: 'M20.4 6.6L16 4a4 4 0 0 1-8 0L3.6 6.6a1 1 0 0 0-.5 1.2l1.2 3.6a1 1 0 0 0 1.2.6L7 11.5V20a1 1 0 0 0 1 1h8a1 1 0 0 0 1-1v-8.5l1.5.5a1 1 0 0 0 1.2-.6l1.2-3.6a1 1 0 0 0-.5-1.2z',
    tag: 'M20.6 13.4l-7.2 7.2a2 2 0 0 1-2.8 0L2 12V2h10l8.6 8.6a2 2 0 0 1 0 2.8z M7 7h.01',
    clock: 'M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20z M12 6v6l4 2',
    pin: 'M20 10c0 6-8 12-8 12s-8-6-8-12a8 8 0 0 1 16 0z M12 13a3 3 0 1 0 0-6 3 3 0 0 0 0 6z',
    ticket: 'M3 9a3 3 0 0 1 0 6v4h18v-4a3 3 0 0 1 0-6V5H3z M13 5v14',
    gift: 'M20 12v10H4V12 M2 7h20v5H2z M12 22V7 M12 7H7.5a2.5 2.5 0 0 1 0-5C11 2 12 7 12 7z M12 7h4.5a2.5 2.5 0 0 0 0-5C13 2 12 7 12 7z',
    image: 'M3 3h18v18H3z M9 10a2 2 0 1 0 0-4 2 2 0 0 0 0 4z M21 15l-5-5L5 21',
    flag: 'M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1z M4 22v-7',
    message: 'M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z',
    megaphone: 'M3 11l18-5v12L3 14v-3z M11.6 16.8a3 3 0 1 1-5.8-1.6',
    star: 'M12 2l3.1 6.3 6.9 1-5 4.9 1.2 6.8L12 17.8 5.8 21l1.2-6.8-5-4.9 6.9-1z',
    file: 'M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z M14 2v6h6 M16 13H8 M16 17H8',
    trend: 'M23 6l-9.5 9.5-5-5L1 18 M17 6h6v6',
    receipt: 'M4 2v20l3-2 3 2 3-2 3 2 3-2 3 2V2l-3 2-3-2-3 2-3-2-3 2z M8 8h8 M8 12h8',
    wallet: 'M21 12V7H5a2 2 0 0 1 0-4h14v4 M3 5v14a2 2 0 0 0 2 2h16v-5 M18 12a2 2 0 0 0 0 4h4v-4z',
    sliders: 'M4 21v-7 M4 10V3 M12 21v-9 M12 8V3 M20 21v-5 M20 12V3 M1 14h6 M9 8h6 M17 16h6',
    key: 'M21 2l-2 2 M11.4 11.6a5.5 5.5 0 1 1-7.8 7.8 5.5 5.5 0 0 1 7.8-7.8z M11.4 11.6L15.5 7.5 M15.5 7.5l3 3L22 7l-3-3',
    shield: 'M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z',
    bug: 'M8 2l1.9 1.9 M16 2l-1.9 1.9 M9 7.1V6a3 3 0 1 1 6 0v1.1 M12 20c-3.3 0-6-2.7-6-6v-3a4 4 0 0 1 4-4h4a4 4 0 0 1 4 4v3c0 3.3-2.7 6-6 6 M12 20v-9 M6.5 13H3 M21 13h-3.5',
  };

  constructor(
    public auth: AuthService,
    public perms: PermissionsService,
    public leadNotify: NewLeadNotifierService,
    public theme: ThemeService,
    public referralChecks: ReferralCheckCountService,
    private router: Router
  ) {}

  /** The page area scrolls on its own (not the window). */
  @ViewChild('content', { static: true }) private content?: ElementRef<HTMLElement>;
  @ViewChild('sidebar', { static: true }) private sidebar?: ElementRef<HTMLElement>;
  private destroyRef = inject(DestroyRef);

  /** Current path (no query or hash), used to highlight the menu item. */
  private path = signal('');

  /**
   * The menu item for the current page: the item whose route is the longest
   * match for the path, so inner pages (an order, a rider, a service's care
   * levels) keep their parent item highlighted.
   */
  activeRoute(): string | null {
    const path = this.path();
    let best: string | null = null;
    let bestLen = 0;
    for (const n of this.nav) {
      for (const r of [n.route, ...(n.also ?? [])]) {
        if ((path === r || path.startsWith(r + '/')) && r.length > bestLen) {
          best = n.route;
          bestLen = r.length;
        }
      }
    }
    return best;
  }

  private syncPath(): void {
    this.path.set(this.router.url.split(/[?#]/)[0]);
    // Keep the highlighted item in view inside the menu (no jump if visible).
    setTimeout(() =>
      this.sidebar?.nativeElement
        .querySelector('.nav-item.active')
        ?.scrollIntoView({ block: 'nearest' })
    );
  }

  ngOnInit(): void {
    // Every new page opens at the top; the menu keeps its own scroll position.
    this.router.events
      .pipe(filter((e) => e instanceof NavigationEnd), takeUntilDestroyed(this.destroyRef))
      .subscribe(() => {
        this.content?.nativeElement.scrollTo({ top: 0, left: 0 });
        this.syncPath();
        this.refreshReferralChecks();
      });
    this.syncPath();

    // Refresh permissions when the shell loads (drives nav + guards), then
    // start the global new-enquiry watcher so alerts fire on ANY page.
    this.perms.load().subscribe({
      next: () => {
        this.leadNotify.start();
        this.refreshReferralChecks();
      },
      error: () => this.leadNotify.start(),
    });
  }

  /** Badge on Customers: referrals waiting for an admin check. */
  private refreshReferralChecks(): void {
    if (this.perms.has('customers.view')) this.referralChecks.refresh();
  }

  /** Jump to the enquiries list from the toast/badge. */
  openLeads(): void {
    this.leadNotify.dismiss();
    this.router.navigate(['/leads']);
  }

  /** Only the nav items the current user is permitted to see. */
  itemsFor(section: string): NavItem[] {
    return this.nav.filter((n) => n.section === section && this.perms.has(n.perm));
  }

  /** Hide a whole section header when it has no visible items. */
  hasItems(section: string): boolean {
    return this.itemsFor(section).length > 0;
  }

  /** The group holding the current page is always open. */
  isOpen(section: string): boolean {
    const active = this.activeRoute();
    if (active && this.nav.some((n) => n.section === section && n.route === active)) return true;
    return !this.collapsed().has(section);
  }

  toggleSection(section: string): void {
    const next = new Set(this.collapsed());
    if (this.isOpen(section)) next.add(section);
    else next.delete(section);
    this.collapsed.set(next);
    try {
      localStorage.setItem(ShellComponent.COLLAPSED_KEY, JSON.stringify([...next]));
    } catch {}
  }

  private static readonly COLLAPSED_KEY = 'pezvo.admin.menuCollapsed';

  private loadCollapsed(): Set<string> {
    try {
      const raw = JSON.parse(localStorage.getItem(ShellComponent.COLLAPSED_KEY) || '[]');
      return new Set(Array.isArray(raw) ? raw.filter((x) => typeof x === 'string') : []);
    } catch {
      return new Set();
    }
  }

  logout(): void {
    this.auth.logout();
    this.perms.clear();
    this.router.navigate(['/login']);
  }
}
