import { Component, OnInit } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { GiftCardsService, GiftCard } from './gift-cards.service';

type GiftCardStatus = 'Active' | 'Redeemed' | 'Expired' | 'Disabled';

@Component({
  selector: 'app-gift-cards-page',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="page">
      <h1>Gift cards</h1>
      <p class="sub">
        Single-use codes (PZGC-XXXX-XXXX) that customers redeem into their
        Pezvo wallet. Redemption only works while <b>Gift cards</b> is switched
        on in Settings → Customer app extras.
      </p>

      <!-- Generate -->
      <div class="card">
        <h2>Generate gift cards</h2>
        <div class="grid">
          <label>
            Amount (₹)
            <input type="number" min="1" [(ngModel)]="form.amount" placeholder="500" />
          </label>
          <label>
            How many (1–200)
            <input type="number" min="1" max="200" [(ngModel)]="form.count" />
          </label>
          <label>
            Expires on (optional)
            <input type="date" [(ngModel)]="form.expiresAt" />
          </label>
          <label class="wide">
            Note (optional)
            <input [(ngModel)]="form.note" maxlength="200" placeholder="Diwali corporate gifting – Acme" />
          </label>
        </div>
        <div class="actions">
          <button class="primary" (click)="generate()" [disabled]="saving">
            {{ saving ? 'Generating…' : 'Generate' }}
          </button>
          <span class="ok" *ngIf="successMsg">{{ successMsg }}</span>
          <span class="err" *ngIf="errorMsg">{{ errorMsg }}</span>
        </div>

        <div class="generated" *ngIf="generated.length">
          <div class="card-head">
            <span class="lbl">{{ generated.length }} new code{{ generated.length === 1 ? '' : 's' }} · ₹{{ generated[0].amount }} each</span>
            <button class="link" (click)="copyAll()">{{ copied ? 'Copied ✓' : 'Copy all' }}</button>
          </div>
          <textarea readonly rows="6" [value]="generatedText"></textarea>
        </div>
      </div>

      <!-- List -->
      <div class="card">
        <div class="card-head">
          <h2 style="margin:0">All gift cards</h2>
          <span class="muted" *ngIf="cards.length">
            {{ count('Active') }} active · {{ count('Redeemed') }} redeemed
          </span>
        </div>
        <p *ngIf="loading">Loading…</p>
        <table *ngIf="!loading && cards.length" class="tbl">
          <thead>
            <tr>
              <th>Code</th>
              <th>Amount</th>
              <th>Status</th>
              <th>Redeemed by</th>
              <th>Created</th>
              <th>Expires</th>
              <th>Redeemed</th>
              <th></th>
            </tr>
          </thead>
          <tbody>
            <tr *ngFor="let c of cards">
              <td class="code">
                {{ c.code }}
                <div class="note" *ngIf="c.note">{{ c.note }}</div>
              </td>
              <td>₹{{ c.amount | number: '1.0-2' }}</td>
              <td>
                <span class="pill" [ngClass]="statusOf(c).toLowerCase()">{{ statusOf(c) }}</span>
              </td>
              <td>
                <ng-container *ngIf="c.redeemedByUserId; else dash">
                  {{ c.redeemedByName || 'Unnamed' }}
                  <div class="muted" *ngIf="c.redeemedByEmail">{{ c.redeemedByEmail }}</div>
                </ng-container>
              </td>
              <td>{{ c.createdAt | date: 'd MMM y' }}</td>
              <td>{{ c.expiresAt ? (c.expiresAt | date: 'd MMM y') : 'Never' }}</td>
              <td>{{ c.redeemedAt ? (c.redeemedAt | date: 'd MMM y, h:mm a') : '—' }}</td>
              <td class="row-actions">
                <button class="link" *ngIf="!c.redeemedAt" (click)="toggle(c)" [disabled]="busyId === c.id">
                  {{ c.isActive ? 'Disable' : 'Enable' }}
                </button>
              </td>
            </tr>
          </tbody>
        </table>
        <ng-template #dash>—</ng-template>
        <p *ngIf="!loading && !cards.length" class="muted">No gift cards yet.</p>
      </div>
    </div>
  `,
  styles: [
    `
      .page { padding: 24px; max-width: 1100px; }
      h1 { margin: 0 0 4px; font-size: 22px; }
      .sub { color: var(--text-muted); margin: 0 0 20px; }
      .card {
        background: #fff; border: 1px solid #e6e6e6; border-radius: 12px;
        padding: 20px; margin-bottom: 20px; color: #1f2937;
      }
      h2 { font-size: 15px; margin: 0 0 16px; }
      .grid { display: grid; grid-template-columns: repeat(3, 1fr); gap: 14px; }
      .grid .wide { grid-column: 1 / -1; }
      label { display: flex; flex-direction: column; font-size: 12px; color: #555; gap: 4px; }
      input, select {
        padding: 8px 10px; border: 1px solid #d4d4d4; border-radius: 8px; font-size: 14px;
      }
      .actions { margin-top: 16px; display: flex; align-items: center; gap: 12px; }
      button.primary {
        background: #044f60; color: #fff; border: none; border-radius: 8px;
        padding: 10px 18px; font-weight: 600; cursor: pointer;
      }
      button.primary:disabled { opacity: 0.6; cursor: default; }
      button.link { background: none; border: none; color: #044f60; cursor: pointer; font-weight: 600; }
      button.link:disabled { opacity: 0.5; cursor: default; }
      .ok { color: #1f6f43; font-size: 13px; }
      .err { color: #c0392b; font-size: 13px; }
      .tbl { width: 100%; border-collapse: collapse; font-size: 13px; }
      .tbl th, .tbl td { text-align: left; padding: 10px 8px; border-bottom: 1px solid #eee; vertical-align: top; }
      .code { font-weight: 700; font-family: monospace; white-space: nowrap; }
      .note { font-family: system-ui; font-weight: 400; font-size: 11px; color: #777; margin-top: 2px; white-space: normal; }
      .muted { color: #6b7280; }
      .pill { padding: 2px 10px; border-radius: 999px; font-size: 11px; font-weight: 600; }
      .pill.active { background: #e6f4ec; color: #1f6f43; }
      .pill.redeemed { background: #e0edff; color: #0a46b4; }
      .pill.expired { background: #fdecea; color: #b42318; }
      .pill.disabled { background: #f0f0f0; color: #888; }
      .card-head { display: flex; align-items: center; justify-content: space-between; margin-bottom: 8px; }
      .row-actions { white-space: nowrap; }
      .lbl { font-size: 13px; font-weight: 600; color: #333; }
      .generated { margin-top: 18px; border-top: 1px solid #ececec; padding-top: 14px; }
      .generated textarea {
        width: 100%; box-sizing: border-box; font-family: monospace; font-size: 13px;
        padding: 10px; border: 1px solid #d4d4d4; border-radius: 8px; resize: vertical;
      }
      @media (max-width: 720px) { .grid { grid-template-columns: 1fr; } }
    `,
  ],
})
export class GiftCardsPageComponent implements OnInit {
  cards: GiftCard[] = [];
  loading = true;
  saving = false;
  busyId: string | null = null;
  successMsg = '';
  errorMsg = '';
  copied = false;
  generated: GiftCard[] = [];

  form = { amount: null as number | null, count: 1 as number | null, expiresAt: '', note: '' };

  constructor(private svc: GiftCardsService) {}

  ngOnInit(): void {
    this.load();
  }

  get generatedText(): string {
    return this.generated.map((c) => c.code).join('\n');
  }

  load(): void {
    this.loading = true;
    this.svc.list().subscribe({
      next: (cards) => {
        this.cards = cards;
        this.loading = false;
      },
      error: () => {
        this.loading = false;
        this.errorMsg = 'Failed to load gift cards.';
      },
    });
  }

  statusOf(c: GiftCard): GiftCardStatus {
    if (c.redeemedAt) return 'Redeemed';
    if (!c.isActive) return 'Disabled';
    if (c.expiresAt && new Date(c.expiresAt).getTime() <= Date.now()) return 'Expired';
    return 'Active';
  }

  count(status: GiftCardStatus): number {
    return this.cards.filter((c) => this.statusOf(c) === status).length;
  }

  generate(): void {
    this.successMsg = '';
    this.errorMsg = '';
    this.copied = false;
    const amount = Number(this.form.amount);
    const count = Number(this.form.count);
    if (!Number.isFinite(amount) || amount <= 0) {
      this.errorMsg = 'Enter an amount greater than ₹0.';
      return;
    }
    if (!Number.isInteger(count) || count < 1 || count > 200) {
      this.errorMsg = 'Count must be a whole number between 1 and 200.';
      return;
    }
    this.saving = true;
    this.svc
      .generate({
        amount,
        count,
        expiresAt: this.form.expiresAt ? new Date(this.form.expiresAt + 'T23:59:59').toISOString() : null,
        note: this.form.note.trim() || null,
      })
      .subscribe({
        next: (created) => {
          this.saving = false;
          this.generated = created;
          this.successMsg = `Generated ${created.length} gift card${created.length === 1 ? '' : 's'}.`;
          this.load();
        },
        error: (e) => {
          this.saving = false;
          this.errorMsg = e?.error?.message || 'Failed to generate gift cards.';
        },
      });
  }

  copyAll(): void {
    const text = this.generatedText;
    const done = () => {
      this.copied = true;
      setTimeout(() => (this.copied = false), 2000);
    };
    if (navigator.clipboard?.writeText) {
      navigator.clipboard.writeText(text).then(done, () => (this.errorMsg = 'Copy failed — select the codes and copy manually.'));
    } else {
      this.errorMsg = 'Copy not supported — select the codes and copy manually.';
    }
  }

  toggle(c: GiftCard): void {
    this.busyId = c.id;
    this.svc.setActive(c.id, !c.isActive).subscribe({
      next: (updated) => {
        this.busyId = null;
        const i = this.cards.findIndex((x) => x.id === c.id);
        if (i >= 0) this.cards[i] = updated;
      },
      error: (e) => {
        this.busyId = null;
        this.errorMsg = e?.error?.message || 'Failed to update gift card.';
      },
    });
  }
}
