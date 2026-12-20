import { Component, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { HttpClient } from '@angular/common/http';
import { RouterLink } from '@angular/router';
import { MissingItem, OrdersService } from '../orders/orders.service';
import { environment } from '../../../environments/environment';

interface DashboardStats {
  totalOrders?: number;
  activeOrders?: number;
  totalRiders?: number;
  totalCustomers?: number;
  todayRevenue?: number;
}

@Component({
  selector: 'app-dashboard',
  standalone: true,
  imports: [CommonModule, RouterLink],
  templateUrl: './dashboard.component.html',
  styleUrl: './dashboard.component.scss',
})
export class DashboardComponent {
  stats = signal<DashboardStats | null>(null);
  loading = signal(true);
  error = signal<string | null>(null);
  /** Open missing pieces + found-after-delivery pieces. Empty or failed → card hidden. */
  missing = signal<MissingItem[]>([]);

  constructor(private http: HttpClient, private orders: OrdersService) {
    this.load();
  }

  loadMissing() {
    this.orders.missingItems().subscribe({
      next: (list) => this.missing.set(list),
      error: () => this.missing.set([]),
    });
  }

  /** "12 min ago", "3 h ago", "2 days ago". */
  ago(iso: string | null): string {
    if (!iso) return '';
    const mins = Math.max(0, Math.round((Date.now() - new Date(iso).getTime()) / 60000));
    if (mins < 1) return 'just now';
    if (mins < 60) return `${mins} min ago`;
    const h = Math.round(mins / 60);
    if (h < 48) return `${h} h ago`;
    return `${Math.round(h / 24)} days ago`;
  }

  load() {
    this.loadMissing();
    this.loading.set(true);
    this.error.set(null);
    this.http
      .get<{ data: DashboardStats } | DashboardStats>(`${environment.apiBaseUrl}/api/admin/dashboard`)
      .subscribe({
        next: (res: any) => {
          // Backend envelope may be { data: {...} } or bare
          this.stats.set(res?.data ?? res ?? {});
          this.loading.set(false);
        },
        error: (err) => {
          this.error.set(err?.error?.message || 'Failed to load dashboard');
          this.loading.set(false);
        },
      });
  }
}
