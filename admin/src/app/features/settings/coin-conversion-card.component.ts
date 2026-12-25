import { Component, OnInit, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { HttpClient } from '@angular/common/http';
import { map } from 'rxjs';
import { environment } from '../../../environments/environment';
import { PermissionsService } from '../../core/permissions.service';

interface Preview {
  customers: number;
  totalCoins: number;
  totalRupees: number;
  rate: number;
  skipTestCustomers: boolean;
  testCustomersSkipped: number;
  messageTemplate: string;
  lastRun: string | null;
}

interface RunResult {
  converted: number;
  totalCoins: number;
  totalRupees: number;
  rate: number;
  testCustomersSkipped: number;
  failed: number;
}

interface LastRun { at: string; customers: number; coins: number; rupees: number }

/**
 * Settings → Rewards (₹) → "Convert all coins to Pezvo Cash". Admin-triggered
 * only: shows what would happen, then converts on confirm. Needs the
 * rewards.convert_coins permission. Safe to run again (only remaining coins).
 */
@Component({
  selector: 'app-coin-conversion-card',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="cc">
      <div class="head">
        <b>Convert all coins to Pezvo Cash</b>
        <span>Each customer’s coins become whole rupees in Pezvo Cash (rounded down) and their coins go to 0. Each customer gets a notification. You can run it again: only coins still left are converted.</span>
      </div>

      <label class="chk">
        <input type="checkbox" [(ngModel)]="skipTest" (ngModelChange)="load()" />
        Leave out test customers
      </label>

      <p *ngIf="loading()">Checking coin balances…</p>
      <div class="nums" *ngIf="preview() as p">
        <div><span class="k">Customers with coins</span><span class="v">{{ p.customers | number }}</span></div>
        <div><span class="k">Coins</span><span class="v">{{ p.totalCoins | number }}</span></div>
        <div><span class="k">Becomes</span><span class="v">₹{{ p.totalRupees | number:'1.0-0' }}</span></div>
        <div><span class="k">Rate</span><span class="v">{{ p.rate }} coins = ₹1</span></div>
      </div>
      <p class="muted" *ngIf="preview() as p">
        <ng-container *ngIf="p.skipTestCustomers && p.testCustomersSkipped > 0">{{ p.testCustomersSkipped }} test customer(s) left out. </ng-container>
        Message: “{{ sample(p) }}”. Save settings first if you changed the rate or message.
      </p>
      <p class="muted" *ngIf="lastRun() as l">Last run {{ l.at | date:'d MMM y, h:mm a' }}: {{ l.customers }} customers, {{ l.coins | number }} coins → ₹{{ l.rupees | number:'1.0-0' }}.</p>

      <p class="ok" *ngIf="done() as d">Done: {{ d.converted }} customers, {{ d.totalCoins | number }} coins → ₹{{ d.totalRupees | number:'1.0-0' }}.<ng-container *ngIf="d.failed"> {{ d.failed }} failed, run it again.</ng-container></p>
      <p class="err" *ngIf="error()">{{ error() }}</p>

      <div class="actions">
        <button type="button" class="btn primary" (click)="convert()"
          [disabled]="!canConvert || running() || !preview() || preview()!.customers === 0">
          {{ running() ? 'Converting…' : 'Convert coins to Pezvo Cash' }}
        </button>
        <span class="muted" *ngIf="!canConvert">You need the “Convert all customers’ coins to Pezvo Cash” permission (Roles & Access).</span>
      </div>
    </div>
  `,
  styles: [`
    .cc { border: 1px solid #e5e7eb; border-radius: 12px; padding: 14px 16px; margin: 12px 0 4px; background: #f4f8f9; display: flex; flex-direction: column; gap: 10px; }
    .head { display: flex; flex-direction: column; gap: 3px; font-size: 13.5px; color: #5b6472; }
    .head b { font-size: 14.5px; color: #1f2937; }
    .chk { display: flex; gap: 8px; align-items: center; font-size: 13.5px; }
    .nums { display: grid; grid-template-columns: repeat(auto-fit, minmax(140px, 1fr)); gap: 8px; }
    .nums div { background: #fff; border: 1px solid #e5e7eb; border-radius: 10px; padding: 8px 10px; display: flex; flex-direction: column; }
    .k { font-size: 12px; color: #5b6472; } .v { font-size: 18px; font-weight: 700; color: #044f60; }
    .muted { font-size: 12.5px; color: #5b6472; margin: 0; }
    .ok { color: #1f6f43; margin: 0; } .err { color: #b42318; margin: 0; }
    .actions { display: flex; gap: 12px; align-items: center; flex-wrap: wrap; }
    .btn { min-height: 40px; padding: 0 16px; border-radius: 10px; font: inherit; font-weight: 600; cursor: pointer; border: 1px solid transparent; }
    .btn.primary { background: #044f60; color: #fff; } .btn:disabled { opacity: .5; cursor: default; }
  `],
})
export class CoinConversionCardComponent implements OnInit {
  private readonly base = `${environment.apiBaseUrl}/api/admin/rewards/convert-coins`;
  skipTest = true;
  readonly preview = signal<Preview | null>(null);
  readonly loading = signal(false);
  readonly running = signal(false);
  readonly done = signal<RunResult | null>(null);
  readonly error = signal('');
  readonly lastRun = signal<LastRun | null>(null);

  constructor(private http: HttpClient, private perms: PermissionsService) {}

  get canConvert() { return this.perms.has('rewards.convert_coins'); }

  ngOnInit(): void { this.load(); }

  load(): void {
    this.loading.set(true);
    this.error.set('');
    this.http.get<{ data: Preview }>(`${this.base}/preview`, { params: { skipTestCustomers: String(this.skipTest) } })
      .pipe(map(r => r.data))
      .subscribe({
        next: p => {
          this.preview.set(p);
          this.loading.set(false);
          try { this.lastRun.set(p.lastRun ? JSON.parse(p.lastRun) as LastRun : null); } catch { this.lastRun.set(null); }
        },
        error: () => { this.loading.set(false); this.error.set('Could not load coin balances.'); },
      });
  }

  sample(p: Preview): string {
    return (p.messageTemplate || '').replace('{coins}', '105').replace('{rupees}', String(Math.floor(105 / (p.rate || 10))));
  }

  convert(): void {
    const p = this.preview();
    if (!p) return;
    const msg = `Convert ${p.totalCoins.toLocaleString('en-IN')} coins of ${p.customers} customers to ₹${Math.floor(p.totalRupees).toLocaleString('en-IN')} Pezvo Cash?` +
      (this.skipTest ? ' Test customers are left out.' : ' Test customers are included.') +
      ' Every customer gets a notification. This cannot be undone.';
    if (!confirm(msg)) return;
    this.running.set(true);
    this.error.set('');
    this.http.post<{ data: RunResult }>(this.base, { skipTestCustomers: this.skipTest })
      .pipe(map(r => r.data))
      .subscribe({
        next: r => { this.running.set(false); this.done.set(r); this.load(); },
        error: e => { this.running.set(false); this.error.set(e?.error?.message || 'Could not convert. Try again.'); },
      });
  }
}
