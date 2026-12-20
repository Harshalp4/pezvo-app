import { Component, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { RouterLink } from '@angular/router';
import { HttpClient } from '@angular/common/http';
import { environment } from '../../../environments/environment';

interface AttentionItem {
  orderId: string;
  orderNumber: string;
  customerName: string;
  status: string;
  detail: string;
  at: string | null;
}

interface AttentionSection {
  key: string;
  title: string;
  hint: string;
  count: number;
  items: AttentionItem[];
}

interface Attention {
  generatedAt: string;
  date: string;
  total: number;
  sections: AttentionSection[];
}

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
  attention = signal<Attention | null>(null);
  attentionError = signal<string | null>(null);
  /** Sections showing every row instead of the first few. */
  expanded = signal<Set<string>>(new Set());
  readonly preview = 5;

  constructor(private http: HttpClient) {
    this.load();
  }

  load() {
    this.loading.set(true);
    this.error.set(null);
    this.loadAttention();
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

  loadAttention() {
    this.attentionError.set(null);
    this.http.get<any>(`${environment.apiBaseUrl}/api/admin/attention`).subscribe({
      next: (res) => this.attention.set(res?.data ?? res ?? null),
      error: (err) => this.attentionError.set(err?.error?.message || 'Could not load what needs attention'),
    });
  }

  toggle(key: string) {
    const next = new Set(this.expanded());
    next.has(key) ? next.delete(key) : next.add(key);
    this.expanded.set(next);
  }

  shown(s: AttentionSection): AttentionItem[] {
    return this.expanded().has(s.key) ? s.items : s.items.slice(0, this.preview);
  }
}
