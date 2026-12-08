import { Component, DestroyRef, ElementRef, OnInit, ViewChild, inject } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { filter } from 'rxjs';
import { CommonModule } from '@angular/common';
import { NavigationEnd, RouterLink, RouterLinkActive, RouterOutlet, Router } from '@angular/router';
import { AuthService } from '../../core/auth.service';
import { PermissionsService } from '../../core/permissions.service';
import { NewLeadNotifierService } from '../../core/new-lead-notifier.service';

interface NavItem {
  label: string;
  icon: string;
  route: string;
  section: string;
  perm?: string; // permission key required to see this item
}

@Component({
  selector: 'app-shell',
  standalone: true,
  imports: [CommonModule, RouterOutlet, RouterLink, RouterLinkActive],
  templateUrl: './shell.component.html',
  styleUrl: './shell.component.scss',
})
export class ShellComponent implements OnInit {
  readonly nav: NavItem[] = [
    { section: 'Overview', label: 'Dashboard', icon: '📊', route: '/dashboard', perm: 'dashboard.view' },
    { section: 'Overview', label: 'Users', icon: '👤', route: '/users', perm: 'roles.manage' },
    { section: 'Overview', label: 'Roles & Access', icon: '🛡️', route: '/roles', perm: 'roles.manage' },
    { section: 'Overview', label: 'App Error Log', icon: '🐞', route: '/error-logs', perm: 'settings.manage' },
    { section: 'Operations', label: 'Facility desk', icon: '🧺', route: '/facility', perm: 'facility.desk' },
    { section: 'Operations', label: 'New Order', icon: '➕', route: '/new-order', perm: 'orders.create' },
    { section: 'Operations', label: 'Old Orders', icon: '🗂️', route: '/old-orders', perm: 'orders.create' },
    { section: 'Operations', label: 'Orders', icon: '📦', route: '/orders', perm: 'orders.view' },
    { section: 'Operations', label: 'Riders', icon: '🛵', route: '/riders', perm: 'riders.view' },
    { section: 'Operations', label: 'Staff', icon: '🧑‍💼', route: '/staff', perm: 'staff.view' },
    { section: 'Operations', label: 'Pickup Slots', icon: '⏰', route: '/slots', perm: 'slots.view' },
    { section: 'Operations', label: 'Customers', icon: '👥', route: '/customers', perm: 'customers.view' },
    { section: 'Operations', label: 'Website Enquiries', icon: '📞', route: '/leads', perm: 'customers.view' },
    { section: 'Operations', label: 'Service Zones', icon: '📍', route: '/service-zones', perm: 'zones.view' },
    { section: 'Finance', label: 'P&L / Earnings', icon: '💰', route: '/finance/pnl', perm: 'finance.view' },
    { section: 'Finance', label: 'Expenses', icon: '🧾', route: '/finance/expenses', perm: 'finance.view' },
    { section: 'Finance', label: 'Payouts', icon: '💸', route: '/finance/payouts', perm: 'finance.view' },
    { section: 'Catalog & Content', label: 'Services & Items', icon: '🧺', route: '/catalog', perm: 'settings.manage' },
    { section: 'Catalog & Content', label: 'Pricing Matrix', icon: '💰', route: '/catalog/pricing', perm: 'settings.manage' },
    { section: 'Marketing', label: 'Coupons', icon: '🎟️', route: '/coupons', perm: 'coupons.view' },
    { section: 'Marketing', label: 'Gift cards', icon: '🎁', route: '/gift-cards', perm: 'coupons.view' },
    { section: 'Marketing', label: 'Banners', icon: '🖼️', route: '/banners', perm: 'banners.view' },
    { section: 'Marketing', label: 'Offer ribbons', icon: '🎀', route: '/offer-ribbons', perm: 'banners.view' },
    { section: 'Marketing', label: 'Welcome Popup', icon: '🎉', route: '/welcome-popup', perm: 'marketing.manage' },
    { section: 'Marketing', label: 'Care Terms', icon: '📋', route: '/care-terms', perm: 'marketing.manage' },
    { section: 'Marketing', label: 'Broadcast', icon: '📣', route: '/broadcast', perm: 'marketing.manage' },
    { section: 'Marketing', label: 'Settings', icon: '⚙️', route: '/settings', perm: 'settings.manage' },
  ];

  readonly sections = ['Overview', 'Operations', 'Finance', 'Catalog & Content', 'Marketing'];

  constructor(
    public auth: AuthService,
    public perms: PermissionsService,
    public leadNotify: NewLeadNotifierService,
    private router: Router
  ) {}

  /** The page area scrolls on its own (not the window). */
  @ViewChild('content', { static: true }) private content?: ElementRef<HTMLElement>;
  private destroyRef = inject(DestroyRef);

  ngOnInit(): void {
    // Every new page opens at the top, wherever the last page was scrolled.
    this.router.events
      .pipe(filter((e) => e instanceof NavigationEnd), takeUntilDestroyed(this.destroyRef))
      .subscribe(() => {
        this.content?.nativeElement.scrollTo({ top: 0, left: 0 });
        window.scrollTo({ top: 0, left: 0 });
      });

    // Refresh permissions when the shell loads (drives nav + guards), then
    // start the global new-enquiry watcher so alerts fire on ANY page.
    this.perms.load().subscribe({
      next: () => this.leadNotify.start(),
      error: () => this.leadNotify.start(),
    });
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

  logout(): void {
    this.auth.logout();
    this.perms.clear();
    this.router.navigate(['/login']);
  }
}
