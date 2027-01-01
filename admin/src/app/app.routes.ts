import { Routes } from '@angular/router';
import { authGuard } from './core/auth.guard';
import { permissionGuard } from './core/permission.guard';
import { settingsLeaveGuard } from './features/settings/settings-leave.guard';

export const routes: Routes = [
  {
    path: 'login',
    loadComponent: () =>
      import('./features/login/login.component').then((m) => m.LoginComponent),
  },
  {
    path: '',
    canActivate: [authGuard],
    loadComponent: () =>
      import('./features/shell/shell.component').then((m) => m.ShellComponent),
    children: [
      { path: '', pathMatch: 'full', redirectTo: 'dashboard' },
      // Hub pages: a front door for each menu area (tiles + live counts).
      ...([
        ['hub/customers', 'customers', 'customers.view'],
        ['hub/marketing', 'marketing', 'marketing.view|coupons.view|banners.view|marketing.manage|settings.manage'],
        ['hub/services', 'catalog', 'settings.manage|slots.view|zones.view|marketing.manage'],
      ] as const).map(([path, hub, perm]) => ({
        path,
        canActivate: [permissionGuard],
        data: { hub, perm },
        loadComponent: () =>
          import('./features/hubs/hub-page.component').then((m) => m.HubPageComponent),
      })),
      {
        path: 'dashboard',
        canActivate: [permissionGuard],
        data: { perm: 'dashboard.view' },
        loadComponent: () =>
          import('./features/dashboard/dashboard.component').then(
            (m) => m.DashboardComponent
          ),
      },
      {
        path: 'roles',
        canActivate: [permissionGuard],
        data: { perm: 'roles.manage' },
        loadComponent: () =>
          import('./features/roles/roles-page.component').then(
            (m) => m.RolesPageComponent
          ),
      },
      {
        path: 'users',
        canActivate: [permissionGuard],
        data: { perm: 'roles.manage' },
        loadComponent: () =>
          import('./features/users/users-page.component').then(
            (m) => m.UsersPageComponent
          ),
      },
      {
        path: 'orders',
        canActivate: [permissionGuard],
        data: { perm: 'orders.view' },
        loadComponent: () =>
          import('./features/orders/orders-list.component').then(
            (m) => m.OrdersListComponent
          ),
      },
      {
        path: 'lookup',
        canActivate: [permissionGuard],
        data: { perm: 'orders.view' },
        loadComponent: () =>
          import('./features/lookup/lookup-page.component').then((m) => m.LookupPageComponent),
      },
      {
        path: 'facility',
        canActivate: [permissionGuard],
        data: { perm: 'facility.desk' },
        loadComponent: () =>
          import('./features/facility/facility-desk.component').then((m) => m.FacilityDeskComponent),
      },
      {
        path: 'facility/garment/:id',
        canActivate: [permissionGuard],
        data: { perm: 'facility.desk' },
        loadComponent: () =>
          import('./features/facility/facility-piece.component').then((m) => m.FacilityPieceComponent),
      },
      {
        path: 'facility/:id',
        canActivate: [permissionGuard],
        data: { perm: 'facility.desk' },
        loadComponent: () =>
          import('./features/facility/facility-order.component').then((m) => m.FacilityOrderComponent),
      },
      {
        path: 'new-order',
        canActivate: [permissionGuard],
        data: { perm: 'orders.create' },
        loadComponent: () =>
          import('./features/new-order/new-order-page.component').then(
            (m) => m.NewOrderPageComponent
          ),
      },
      {
        path: 'old-orders',
        canActivate: [permissionGuard],
        data: { perm: 'orders.create' },
        loadComponent: () =>
          import('./features/old-orders/old-orders-page.component').then(
            (m) => m.OldOrdersPageComponent
          ),
      },
      {
        path: 'orders/:id',
        canActivate: [permissionGuard],
        data: { perm: 'orders.view' },
        loadComponent: () =>
          import('./features/orders/order-detail.component').then(
            (m) => m.OrderDetailComponent
          ),
      },
      {
        path: 'riders',
        canActivate: [permissionGuard],
        data: { perm: 'riders.view' },
        loadComponent: () =>
          import('./features/riders/riders-list.component').then(
            (m) => m.RidersListComponent
          ),
      },
      {
        path: 'riders/:id',
        canActivate: [permissionGuard],
        data: { perm: 'riders.view' },
        loadComponent: () =>
          import('./features/riders/rider-detail.component').then(
            (m) => m.RiderDetailComponent
          ),
      },
      {
        path: 'staff',
        canActivate: [permissionGuard],
        data: { perm: 'staff.view' },
        loadComponent: () =>
          import('./features/staff/staff-page.component').then(
            (m) => m.StaffPageComponent
          ),
      },
      {
        path: 'slots',
        canActivate: [permissionGuard],
        data: { perm: 'slots.view' },
        loadComponent: () =>
          import('./features/slots/slots-page.component').then(
            (m) => m.SlotsPageComponent
          ),
      },
      {
        path: 'customers',
        canActivate: [permissionGuard],
        data: { perm: 'customers.view' },
        loadComponent: () =>
          import('./features/customers/customers-list.component').then(
            (m) => m.CustomersListComponent
          ),
      },
      {
        // Callback requests from the marketing website.
        path: 'visitors',
        canActivate: [permissionGuard],
        data: { perm: 'customers.view' },
        loadComponent: () =>
          import('./features/visitors/visitors-page.component').then(
            (m) => m.VisitorsPageComponent
          ),
      },
      {
        path: 'insights',
        canActivate: [permissionGuard],
        data: { perm: 'customers.view' },
        loadComponent: () =>
          import('./features/insights/insights-page.component').then(
            (m) => m.InsightsPageComponent
          ),
      },
      {
        path: 'leads',
        canActivate: [permissionGuard],
        data: { perm: 'customers.view' },
        loadComponent: () =>
          import('./features/leads/leads-list.component').then(
            (m) => m.LeadsListComponent
          ),
      },
      {
        path: 'customers/:id',
        canActivate: [permissionGuard],
        data: { perm: 'customers.view' },
        loadComponent: () =>
          import('./features/customers/customer-detail.component').then(
            (m) => m.CustomerDetailComponent
          ),
      },
      {
        path: 'marketing/sources',
        canActivate: [permissionGuard],
        data: { perm: 'marketing.view' },
        loadComponent: () =>
          import('./features/marketing/marketing-sources-page.component').then(
            (m) => m.MarketingSourcesPageComponent
          ),
      },
      {
        path: 'marketing/channels',
        canActivate: [permissionGuard],
        data: { perm: 'marketing.view' },
        loadComponent: () =>
          import('./features/marketing/marketing-channels-page.component').then(
            (m) => m.MarketingChannelsPageComponent
          ),
      },
      { path: 'marketing', pathMatch: 'full', redirectTo: 'marketing/sources' },
      {
        path: 'reviews',
        canActivate: [permissionGuard],
        data: { perm: 'marketing.view' },
        loadComponent: () =>
          import('./features/reviews/reviews-page.component').then((m) => m.ReviewsPageComponent),
      },
      {
        path: 'coupons',
        canActivate: [permissionGuard],
        data: { perm: 'coupons.view' },
        loadComponent: () =>
          import('./features/coupons/coupons-page.component').then(
            (m) => m.CouponsPageComponent
          ),
      },
      {
        path: 'price-offers',
        canActivate: [permissionGuard],
        data: { perm: 'coupons.view' },
        loadComponent: () =>
          import('./features/price-offers/price-offers-page.component').then(
            (m) => m.PriceOffersPageComponent
          ),
      },
      {
        path: 'gift-cards',
        canActivate: [permissionGuard],
        data: { perm: 'coupons.view' },
        loadComponent: () =>
          import('./features/gift-cards/gift-cards-page.component').then(
            (m) => m.GiftCardsPageComponent
          ),
      },
      {
        path: 'banners',
        canActivate: [permissionGuard],
        data: { perm: 'banners.view' },
        loadComponent: () =>
          import('./features/banners/banners-page.component').then(
            (m) => m.BannersPageComponent
          ),
      },
      {
        path: 'offer-ribbons',
        canActivate: [permissionGuard],
        data: { perm: 'banners.view' },
        loadComponent: () =>
          import('./features/offer-ribbons/offer-ribbons-page.component').then(
            (m) => m.OfferRibbonsPageComponent
          ),
      },
      {
        path: 'service-zones',
        canActivate: [permissionGuard],
        data: { perm: 'zones.view' },
        loadComponent: () =>
          import('./features/zones/zones-page.component').then(
            (m) => m.ZonesPageComponent
          ),
      },
      {
        path: 'welcome-popup',
        canActivate: [permissionGuard],
        data: { perm: 'marketing.manage' },
        loadComponent: () =>
          import('./features/welcome-popup/welcome-popup-page.component').then(
            (m) => m.WelcomePopupPageComponent
          ),
      },
      {
        path: 'care-terms',
        canActivate: [permissionGuard],
        data: { perm: 'marketing.manage' },
        loadComponent: () =>
          import('./features/care-terms/care-terms-page.component').then(
            (m) => m.CareTermsPageComponent
          ),
      },
      // Settings home (category tiles + search) and one page per category.
      // Alarm settings alone (quiet hours, test orders) open them too.
      ...['settings', 'settings/:category'].map((path) => ({
        path,
        canActivate: [permissionGuard],
        canDeactivate: [settingsLeaveGuard],
        data: { perm: 'settings.manage|alarms.settings' },
        loadComponent: () =>
          import('./features/settings/settings-page.component').then(
            (m) => m.SettingsPageComponent
          ),
      })),
      {
        path: 'error-logs',
        canActivate: [permissionGuard],
        data: { perm: 'settings.manage' },
        loadComponent: () =>
          import('./features/error-logs/error-logs-page.component').then(
            (m) => m.ErrorLogsPageComponent
          ),
      },
      {
        path: 'broadcast',
        canActivate: [permissionGuard],
        data: { perm: 'marketing.manage' },
        loadComponent: () =>
          import('./features/notifications/notifications-page.component').then(
            (m) => m.NotificationsPageComponent
          ),
      },
      {
        path: 'finance/pnl',
        canActivate: [permissionGuard],
        data: { perm: 'finance.view' },
        loadComponent: () =>
          import('./features/finance/finance-page.component').then(
            (m) => m.FinancePageComponent
          ),
      },
      {
        path: 'finance/expenses',
        canActivate: [permissionGuard],
        data: { perm: 'finance.view' },
        loadComponent: () =>
          import('./features/finance/expenses-page.component').then(
            (m) => m.ExpensesPageComponent
          ),
      },
      {
        path: 'finance/payouts',
        canActivate: [permissionGuard],
        data: { perm: 'finance.view' },
        loadComponent: () =>
          import('./features/finance/payouts-page.component').then(
            (m) => m.PayoutsPageComponent
          ),
      },
      {
        path: 'catalog',
        canActivate: [permissionGuard],
        data: { perm: 'settings.manage' },
        loadComponent: () =>
          import('./features/catalog/catalog-page.component').then(
            (m) => m.CatalogPageComponent
          ),
      },
      {
        path: 'catalog/pricing',
        canActivate: [permissionGuard],
        data: { perm: 'settings.manage' },
        loadComponent: () =>
          import('./features/catalog/pricing-matrix.component').then(
            (m) => m.PricingMatrixComponent
          ),
      },
      {
        path: 'catalog/services/:id/care-levels',
        canActivate: [permissionGuard],
        data: { perm: 'settings.manage' },
        loadComponent: () =>
          import('./features/catalog/care-levels.component').then(
            (m) => m.CareLevelsComponent
          ),
      },
    ],
  },
  { path: '**', redirectTo: '' },
];
