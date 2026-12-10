import { Component, OnInit, computed, signal } from '@angular/core';
import { CommonModule, DatePipe } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { HttpClient } from '@angular/common/http';
import { environment } from '../../../environments/environment';

interface ErrorLog {
  id: string;
  phone: string | null;
  userName: string | null;
  errorMessage: string;
  stackTrace: string | null;
  screen: string | null;
  appVersion: string | null;
  platform: string | null;
  deviceInfo: string | null;
  severity: string;
  createdAt: string;
}

interface Stats {
  today: number;
  thisWeek: number;
  total: number;
  topScreens: { screen: string; count: number }[];
}

/**
 * App error log — every server/unexpected error a customer hits is reported here
 * by the app (fire-and-forget), so the team is alerted to real problems without
 * the user ever seeing a raw technical message.
 */
@Component({
  selector: 'app-error-logs-page',
  standalone: true,
  imports: [CommonModule, FormsModule, DatePipe],
  template: `
    <div class="page">
      <h1>App Error Log</h1>
      <p class="sub">
        Errors reported by the customer app in real time. Users see a friendly
        message; the raw detail lands here so you can act on it.
      </p>

      <div class="stats" *ngIf="stats() as s">
        <div class="stat"><span class="n">{{ s.today }}</span><span class="l">Today</span></div>
        <div class="stat"><span class="n">{{ s.thisWeek }}</span><span class="l">This week</span></div>
        <div class="stat"><span class="n">{{ s.total }}</span><span class="l">All time</span></div>
      </div>

      <div class="bar">
        <select [(ngModel)]="severity" (change)="applyFilters()">
          <option value="">All severities</option>
          <option value="error">Error</option>
          <option value="warning">Warning</option>
          <option value="fatal">Fatal</option>
        </select>
        <input placeholder="Filter by screen…" [(ngModel)]="screen" (keyup.enter)="applyFilters()" />
        <button (click)="applyFilters()">Refresh</button>
        <span class="count" *ngIf="!loading()">{{ total() }} total</span>
      </div>

      <p *ngIf="loading()">Loading…</p>
      <p class="err" *ngIf="error()">{{ error() }}</p>

      <div class="card" *ngIf="!loading() && logs().length">
        <table>
          <thead>
            <tr>
              <th>When</th><th>Sev</th><th>Message</th><th>Screen</th>
              <th>Build</th><th>Platform</th><th>User</th><th></th>
            </tr>
          </thead>
          <tbody>
            <tr *ngFor="let e of logs()" [class.fatal]="e.severity === 'fatal'"
                class="clickable" (click)="selected.set(e)">
              <td class="mono">{{ e.createdAt | date: 'MMM d, HH:mm' }}</td>
              <td><span class="sev" [class]="e.severity">{{ e.severity }}</span></td>
              <td class="msg" [title]="e.errorMessage">{{ e.errorMessage }}</td>
              <td>{{ e.screen || '—' }}</td>
              <td class="mono">{{ e.appVersion || '—' }}</td>
              <td>{{ e.platform || '—' }}</td>
              <td>{{ e.userName || e.phone || '—' }}</td>
              <td>
                <button class="del" title="Delete this log"
                        [disabled]="deletingId() === e.id"
                        (click)="$event.stopPropagation(); remove(e)">🗑</button>
              </td>
            </tr>
          </tbody>
        </table>

        <div class="pager">
          <span class="range">{{ rangeLabel() }}</span>
          <div class="pgbtns">
            <button (click)="prevPage()" [disabled]="page() <= 1 || loading()">‹ Prev</button>
            <span class="pageno">Page {{ page() }} / {{ pageCount() }}</span>
            <button (click)="nextPage()" [disabled]="page() >= pageCount() || loading()">Next ›</button>
          </div>
        </div>
      </div>

      <!-- Full detail — everything captured about this error + who hit it. -->
      <div class="overlay" *ngIf="selected() as e" (click)="selected.set(null)">
        <div class="detail" (click)="$event.stopPropagation()">
          <div class="dhead">
            <span class="sev" [class]="e.severity">{{ e.severity }}</span>
            <span class="dtitle">Error detail</span>
            <button class="ddel" (click)="remove(e); selected.set(null)">🗑 Delete</button>
            <button class="x" (click)="selected.set(null)">✕</button>
          </div>
          <div class="dbody">
            <div class="grid">
              <div class="f"><span class="k">When</span><span class="v">{{ e.createdAt | date: 'medium' }}</span></div>
              <div class="f"><span class="k">Screen</span><span class="v">{{ e.screen || '—' }}</span></div>
              <div class="f"><span class="k">User</span><span class="v">{{ e.userName || '—' }}</span></div>
              <div class="f"><span class="k">Phone</span><span class="v">{{ e.phone || '—' }}</span></div>
              <div class="f"><span class="k">App build</span><span class="v">{{ e.appVersion || '—' }}</span></div>
              <div class="f"><span class="k">Platform</span><span class="v">{{ e.platform || '—' }}</span></div>
              <div class="f wide"><span class="k">Device</span><span class="v">{{ e.deviceInfo || '—' }}</span></div>
            </div>
            <div class="block">
              <div class="k">Message</div>
              <pre class="pre">{{ e.errorMessage }}</pre>
            </div>
            <div class="block" *ngIf="e.stackTrace">
              <div class="k">Stack trace</div>
              <pre class="pre stack">{{ e.stackTrace }}</pre>
            </div>
          </div>
        </div>
      </div>
      <p *ngIf="!loading() && !logs().length && !error()" class="empty">
        🎉 No errors reported. Nothing to see here.
      </p>
    </div>
  `,
  styles: [
    `
      .page { padding: 24px; max-width: 1100px; }
      h1 { margin: 0 0 4px; font-size: 22px; color: var(--text); }
      .sub { color: var(--text-muted); margin: 0 0 18px; }
      .stats { display: flex; gap: 12px; margin-bottom: 18px; }
      .stat {
        background: #fff; border: 1px solid #e6e6e6; border-radius: 12px;
        padding: 14px 20px; display: flex; flex-direction: column; min-width: 96px;
      }
      .stat .n { font-size: 24px; font-weight: 800; color: #044f60; }
      .stat .l { font-size: 12px; color: #6b6b6b; }
      .bar { display: flex; gap: 10px; align-items: center; margin-bottom: 14px; flex-wrap: wrap; }
      select, input {
        padding: 8px 11px; border: 1px solid #d4d4d4; border-radius: 8px; font-size: 14px; color: #1f2937;
      }
      button {
        background: #044f60; color: #fff; border: none; border-radius: 8px;
        padding: 8px 16px; font-weight: 600; cursor: pointer;
      }
      .count { color: var(--text-muted); font-size: 13px; margin-left: auto; }
      .card { background: #fff; border: 1px solid #e6e6e6; border-radius: 12px; overflow: auto; }
      table { width: 100%; border-collapse: collapse; font-size: 13px; color: #1f2937; }
      th, td { text-align: left; padding: 10px 12px; border-bottom: 1px solid #f0f0f0; vertical-align: top; }
      th { font-size: 11px; text-transform: uppercase; letter-spacing: .04em; color: #9096a0; background: #fafafa; }
      tr.fatal { background: #fff5f5; }
      .mono { font-variant-numeric: tabular-nums; white-space: nowrap; color: #6b6b6b; }
      .msg { max-width: 420px; }
      .sev { font-size: 10.5px; font-weight: 800; padding: 2px 8px; border-radius: 999px; text-transform: uppercase; }
      .sev.error { background: #fde8e8; color: #c0392b; }
      .sev.warning { background: #fef3cd; color: #8a6d00; }
      .sev.fatal { background: #c0392b; color: #fff; }
      .err { color: #c0392b; }
      .empty { color: var(--success-text); font-size: 15px; padding: 24px 0; }
      tr.clickable { cursor: pointer; }
      tr.clickable:hover td { background: #f7f9ff; }
      /* detail overlay */
      .overlay {
        position: fixed; inset: 0; background: rgba(15, 23, 42, 0.5);
        display: flex; align-items: center; justify-content: center; padding: 24px; z-index: 50;
      }
      .detail {
        background: #fff; border-radius: 14px; width: min(720px, 100%);
        max-height: 86vh; display: flex; flex-direction: column; overflow: hidden;
        box-shadow: 0 24px 60px -20px rgba(0, 0, 0, 0.5);
      }
      .dhead {
        display: flex; align-items: center; gap: 10px; padding: 14px 18px; border-bottom: 1px solid #eee;
      }
      .dtitle { font-weight: 800; color: #1f2937; font-size: 15px; }
      .x { margin-left: auto; border: none; background: #f0f0f0; color: #333; border-radius: 8px;
        width: 30px; height: 30px; cursor: pointer; font-size: 14px; padding: 0; }
      .dbody { padding: 16px 18px; overflow: auto; }
      .grid { display: grid; grid-template-columns: 1fr 1fr; gap: 10px 20px; margin-bottom: 14px; }
      .f { display: flex; flex-direction: column; }
      .f.wide { grid-column: 1 / -1; }
      .f .k { font-size: 10.5px; text-transform: uppercase; letter-spacing: .04em; color: #9096a0; }
      .f .v { font-size: 13.5px; color: #1f2937; font-weight: 600; }
      .block { margin-top: 12px; }
      .block .k { font-size: 10.5px; text-transform: uppercase; letter-spacing: .04em; color: #9096a0; margin-bottom: 4px; }
      .pre {
        background: #0f1622; color: #e9eef6; border-radius: 10px; padding: 12px 14px;
        font-size: 12px; line-height: 1.5; overflow: auto; white-space: pre-wrap; word-break: break-word; margin: 0;
      }
      .pre.stack { max-height: 320px; white-space: pre; }
      .del {
        border: 1px solid #f0c9c6; background: #fff; color: #b3261e;
        border-radius: 7px; padding: 4px 8px; cursor: pointer; font-size: 13px;
      }
      .del:hover { background: #fdecea; }
      .del:disabled { opacity: .5; cursor: default; }
      .ddel {
        margin-left: auto; border: 1px solid #f0c9c6; background: #fff; color: #b3261e;
        border-radius: 8px; padding: 5px 12px; cursor: pointer; font-weight: 600; font-size: 13px;
      }
      .ddel:hover { background: #fdecea; }
      .pager {
        display: flex; align-items: center; justify-content: space-between;
        gap: 12px; padding: 12px 14px; border-top: 1px solid #eef2f9; flex-wrap: wrap;
      }
      .pager .range { color: #5b6b86; font-size: 12px; }
      .pgbtns { display: flex; align-items: center; gap: 10px; }
      .pgbtns button {
        border: 1px solid #cdd6e4; background: #fff; color: #05495a;
        border-radius: 8px; padding: 6px 12px; font-size: 12px; font-weight: 600; cursor: pointer;
      }
      .pgbtns button:disabled { opacity: .45; cursor: default; }
      .pgbtns .pageno { font-size: 12px; color: #05495a; font-weight: 600; }
    `,
  ],
})
export class ErrorLogsPageComponent implements OnInit {
  private readonly base = `${environment.apiBaseUrl}/api/admin/error-logs`;

  logs = signal<ErrorLog[]>([]);
  stats = signal<Stats | null>(null);
  total = signal(0);
  loading = signal(false);
  error = signal<string | null>(null);
  severity = '';
  screen = '';
  selected = signal<ErrorLog | null>(null);
  deletingId = signal<string | null>(null);

  // Server-side pagination.
  page = signal(1);
  pageSize = 25;
  pageCount = computed(() => Math.max(1, Math.ceil(this.total() / this.pageSize)));
  rangeLabel = computed(() => {
    const t = this.total();
    if (t === 0) return '0';
    const from = (this.page() - 1) * this.pageSize + 1;
    const to = Math.min(this.page() * this.pageSize, t);
    return `${from}–${to} of ${t}`;
  });

  constructor(private http: HttpClient) {}

  ngOnInit(): void {
    this.loadStats();
    this.load();
  }

  load(): void {
    this.loading.set(true);
    this.error.set(null);
    const params: Record<string, string> = {
      page: String(this.page()),
      pageSize: String(this.pageSize),
    };
    if (this.severity) params['severity'] = this.severity;
    if (this.screen.trim()) params['screen'] = this.screen.trim();
    this.http.get<{ data: { total: number; logs: ErrorLog[] } }>(this.base, { params }).subscribe({
      next: (r) => {
        this.logs.set(r.data?.logs ?? []);
        this.total.set(r.data?.total ?? 0);
        this.loading.set(false);
      },
      error: (e) => {
        this.error.set(e?.error?.message || 'Failed to load error logs');
        this.loading.set(false);
      },
    });
  }

  /** Reset to page 1 (used by the filters' Refresh button). */
  applyFilters(): void {
    this.page.set(1);
    this.load();
  }

  prevPage(): void {
    if (this.page() <= 1) return;
    this.page.update((p) => p - 1);
    this.load();
  }

  nextPage(): void {
    if (this.page() >= this.pageCount()) return;
    this.page.update((p) => p + 1);
    this.load();
  }

  remove(e: ErrorLog): void {
    if (!confirm('Delete this error log? This cannot be undone.')) return;
    this.deletingId.set(e.id);
    this.http.delete<{ success: boolean }>(`${this.base}/${e.id}`).subscribe({
      next: () => {
        this.deletingId.set(null);
        if (this.logs().length === 1 && this.page() > 1) {
          this.page.update((p) => p - 1);
        }
        this.load();
        this.loadStats();
      },
      error: (err) => {
        this.deletingId.set(null);
        this.error.set(err?.error?.message || 'Could not delete log');
      },
    });
  }

  loadStats(): void {
    this.http.get<{ data: Stats }>(`${this.base}/stats`).subscribe({
      next: (r) => this.stats.set(r.data),
      error: () => {},
    });
  }
}
