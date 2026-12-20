import { Component, OnInit } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import {
  CouponsService,
  PromoCode,
  CreatePromoCodeRequest,
  UpdatePromoCodeRequest,
  PromoCodeReport,
  UserSearchResult,
  MarketingChannelLite,
} from './coupons.service';

@Component({
  selector: 'app-coupons-page',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="page">
      <h1>Coupons & Campaigns</h1>
      <p class="sub">
        Create public promo codes (e.g. DIWALI50) that customers type at
        checkout. Per-user and total limits are enforced automatically.
      </p>

      <!-- Create form -->
      <div class="card">
        <h2>New campaign code</h2>
        <div class="grid">
          <label>
            Code
            <input [(ngModel)]="form.code" placeholder="DIWALI50" />
          </label>
          <label>
            Title
            <input [(ngModel)]="form.title" placeholder="Diwali offer" />
          </label>
          <label>
            Type
            <select [(ngModel)]="form.type">
              <option value="PercentDiscount">% discount</option>
              <option value="FlatDiscount">Flat ₹ off</option>
            </select>
          </label>
          <label>
            Value ({{ form.type === 'PercentDiscount' ? '%' : '₹' }})
            <input type="number" [(ngModel)]="form.value" />
          </label>
          <label>
            Min order (₹)
            <input type="number" [(ngModel)]="form.minOrderAmount" />
          </label>
          <label *ngIf="form.type === 'PercentDiscount'">
            Max discount (₹, optional)
            <input type="number" [(ngModel)]="form.maxDiscountAmount" />
          </label>
          <label>
            Uses per customer
            <input type="number" [(ngModel)]="form.maxPerUser" min="1" />
          </label>
          <label>
            Total redemptions (blank = unlimited)
            <input type="number" [(ngModel)]="form.maxTotalRedemptions" />
          </label>
          <label>
            Expires on
            <input type="date" [(ngModel)]="form.expiresAt" />
          </label>
          <label>
            Visibility
            <select [(ngModel)]="form.isHidden">
              <option [ngValue]="false">Public — shown in app</option>
              <option [ngValue]="true">Hidden — influencer / private</option>
            </select>
          </label>
          <label>
            Eligibility
            <select [(ngModel)]="form.newCustomersOnly">
              <option [ngValue]="false">All customers</option>
              <option [ngValue]="true">New customers only (first order)</option>
            </select>
          </label>
          <label>
            Source type
            <select [(ngModel)]="form.sourceType">
              <option [ngValue]="null">— none —</option>
              <option *ngFor="let s of sourceTypes" [ngValue]="s">{{ s }}</option>
            </select>
          </label>
          <label>
            Source name
            <input [(ngModel)]="form.sourceName" placeholder="Influencer – Riya" />
          </label>
          <label>
            Marketing channel
            <select [(ngModel)]="form.marketingChannelId">
              <option [ngValue]="null">— none —</option>
              <option *ngFor="let ch of channelOptions(null)" [ngValue]="ch.id">{{ ch.name }} ({{ ch.type }})</option>
            </select>
          </label>
        </div>
        <p class="hint">
          Tip: set <b>Value = 0</b> for a tracking-only code (no discount, pure
          attribution). Hidden + New-customers-only + Influencer source = a
          private influencer code.
        </p>

        <label>
          <input type="checkbox" [(ngModel)]="form.isActive" />
          Activate immediately (leave unchecked to save an inactive draft)
        </label>
        <div class="actions">
          <button class="primary" (click)="create()" [disabled]="saving">
            {{ saving ? 'Saving…' : (form.isActive ? 'Create active code' : 'Save inactive draft') }}
          </button>
          <span class="ok" *ngIf="successMsg">{{ successMsg }}</span>
          <span class="err" *ngIf="errorMsg">{{ errorMsg }}</span>
        </div>
      </div>

      <!-- Issue personal coupon -->
      <div class="card">
        <h2>Issue personal coupon</h2>
        <p class="sub" style="margin-top:-8px">
          Send a private coupon to specific customers. Search by name, phone or
          email, pick the recipients, then issue.
        </p>

        <label>
          Find customers
          <div class="search-row">
            <input
              [(ngModel)]="userQuery"
              (keyup.enter)="searchUsers()"
              placeholder="Search name, phone or email…"
            />
            <button class="primary" (click)="searchUsers()" [disabled]="searching">
              {{ searching ? 'Searching…' : 'Search' }}
            </button>
          </div>
        </label>

        <ul class="results" *ngIf="searchResults.length">
          <li *ngFor="let u of searchResults" (click)="addUser(u)">
            <span class="r-name">{{ u.name || 'Unnamed' }}</span>
            <span class="muted">{{ u.phone }}{{ u.email ? ' · ' + u.email : '' }}</span>
          </li>
        </ul>
        <p *ngIf="searchedOnce && !searching && !searchResults.length" class="muted">
          No customers found.
        </p>

        <div class="chips" *ngIf="selectedUsers.length">
          <span class="chip" *ngFor="let u of selectedUsers">
            {{ u.name || 'Unnamed' }} · {{ u.phone }}
            <button class="chip-x" (click)="removeUser(u.id)">×</button>
          </span>
        </div>

        <div class="grid" style="margin-top:16px">
          <label>
            Code
            <input [(ngModel)]="personal.code" placeholder="leave blank to auto-generate" />
          </label>
          <label>
            Type
            <select [(ngModel)]="personal.type">
              <option value="PercentDiscount">% discount</option>
              <option value="FlatDiscount">Flat ₹ off</option>
            </select>
          </label>
          <label>
            Value ({{ personal.type === 'PercentDiscount' ? '%' : '₹' }})
            <input type="number" [(ngModel)]="personal.value" />
          </label>
          <label>
            Min order (₹)
            <input type="number" [(ngModel)]="personal.minOrderAmount" />
          </label>
          <label>
            Expires on
            <input type="date" [(ngModel)]="personal.expiresAt" />
          </label>
        </div>
        <p class="hint">Leave the code blank and one will be auto-generated.</p>

        <div class="actions">
          <button
            class="primary"
            (click)="issuePersonal()"
            [disabled]="issuing || !selectedUsers.length"
          >
            {{ issuing ? 'Issuing…' : 'Issue coupon' }}
          </button>
          <span class="ok" *ngIf="personalMsg">{{ personalMsg }}</span>
          <span class="err" *ngIf="personalErr">{{ personalErr }}</span>
        </div>
      </div>

      <!-- List -->
      <div class="card">
        <h2>Existing codes</h2>
        <p *ngIf="loading">Loading…</p>
        <table *ngIf="!loading && coupons.length" class="tbl">
          <thead>
            <tr>
              <th>Code</th>
              <th>Title</th>
              <th>Discount</th>
              <th>Min order</th>
              <th>Used</th>
              <th>Per user</th>
              <th>Expires</th>
              <th>Status</th>
              <th></th>
            </tr>
          </thead>
          <tbody>
            <tr *ngFor="let c of coupons">
              <td class="code">
                {{ c.code }}
                <div class="tags">
                  <span *ngIf="c.isHidden" class="tag hid">Hidden</span>
                  <span *ngIf="c.newCustomersOnly" class="tag new">New only</span>
                  <span *ngIf="c.sourceName" class="tag src">{{ c.sourceName }}</span>
                  <span *ngIf="channelName(c.marketingChannelId) as ch" class="tag src">📣 {{ ch }}</span>
                </div>
              </td>
              <td>{{ c.title }}</td>
              <td>
                {{ c.value === 0 ? 'Tracking' : (c.type === 'PercentDiscount' ? c.value + '%' : '₹' + c.value) }}
                <span *ngIf="c.maxDiscountAmount" class="muted">
                  (max ₹{{ c.maxDiscountAmount }})</span
                >
              </td>
              <td>₹{{ c.minOrderAmount }}</td>
              <td>
                {{ c.timesRedeemed }}{{ c.maxTotalRedemptions ? ' / ' + c.maxTotalRedemptions : '' }}
              </td>
              <td>{{ c.maxPerUser }}</td>
              <td>{{ c.expiresAt | date: 'd MMM y' }}</td>
              <td>
                <span class="pill" [class.on]="c.isActive" [class.off]="!c.isActive">
                  {{ c.isActive ? 'Active' : 'Inactive' }}
                </span>
              </td>
              <td class="row-actions">
                <button class="link" (click)="startEdit(c)">Edit</button>
                <button class="link" (click)="toggle(c)">
                  {{ c.isActive ? 'Deactivate' : 'Activate' }}
                </button>
              </td>
            </tr>
          </tbody>
        </table>
        <p *ngIf="!loading && !coupons.length" class="muted">
          No campaign codes yet.
        </p>
      </div>

      <!-- Campaigns / attribution report -->
      <div class="card">
        <div class="card-head">
          <h2 style="margin:0">Campaign performance</h2>
          <button
            class="link"
            (click)="exportCsv()"
            *ngIf="report.length"
          >
            ⭳ Export CSV
          </button>
        </div>
        <p class="sub" style="margin-top:8px">
          Signups = new customers acquired through the code (first-touch).
          Revenue = gross value of orders that used it.
        </p>
        <p *ngIf="reportLoading">Loading…</p>
        <table *ngIf="!reportLoading && report.length" class="tbl">
          <thead>
            <tr>
              <th>Source</th>
              <th>Code</th>
              <th>Signups</th>
              <th>Orders</th>
              <th>Revenue</th>
              <th>Discount given</th>
              <th>Redemptions</th>
              <th>Status</th>
            </tr>
          </thead>
          <tbody>
            <tr *ngFor="let r of report">
              <td>
                {{ r.sourceName || '—' }}
                <span *ngIf="r.sourceType" class="muted">({{ r.sourceType }})</span>
              </td>
              <td class="code">{{ r.code }}</td>
              <td>{{ r.signups }}</td>
              <td>{{ r.orders }}</td>
              <td>₹{{ r.revenue | number: '1.0-0' }}</td>
              <td>₹{{ r.discountGiven | number: '1.0-0' }}</td>
              <td>
                {{ r.redemptions }}{{ r.maxTotalRedemptions ? ' / ' + r.maxTotalRedemptions : '' }}
              </td>
              <td>
                <span class="pill" [class.on]="r.isActive" [class.off]="!r.isActive">
                  {{ r.isActive ? 'Active' : 'Inactive' }}
                </span>
              </td>
            </tr>
          </tbody>
        </table>
        <p *ngIf="!reportLoading && !report.length" class="muted">
          No data yet — create a code and it will appear here.
        </p>
      </div>

      <!-- Edit code modal -->
      <div class="overlay" *ngIf="editing" (click)="cancelEdit()">
        <div class="modal" (click)="$event.stopPropagation()">
          <h2>Edit {{ editing.code }}</h2>
          <div class="grid">
            <label>
              Title
              <input [(ngModel)]="editForm.title" />
            </label>
            <label>
              Type
              <select [(ngModel)]="editForm.type">
                <option value="PercentDiscount">% discount</option>
                <option value="FlatDiscount">Flat ₹ off</option>
              </select>
            </label>
            <label>
              Value ({{ editForm.type === 'PercentDiscount' ? '%' : '₹' }})
              <input type="number" [(ngModel)]="editForm.value" />
            </label>
            <label>
              Min order (₹)
              <input type="number" [(ngModel)]="editForm.minOrderAmount" />
            </label>
            <label *ngIf="editForm.type === 'PercentDiscount'">
              Max discount (₹)
              <input type="number" [(ngModel)]="editForm.maxDiscountAmount" />
            </label>
            <label>
              Uses per customer
              <input type="number" [(ngModel)]="editForm.maxPerUser" min="1" />
            </label>
            <label>
              Total redemptions (blank = unlimited)
              <input type="number" [(ngModel)]="editForm.maxTotalRedemptions" />
            </label>
            <label>
              Expires on
              <input type="date" [(ngModel)]="editExpiresDate" />
            </label>
            <label>
              Visibility
              <select [(ngModel)]="editForm.isHidden">
                <option [ngValue]="false">Public — shown in app</option>
                <option [ngValue]="true">Hidden — influencer / private</option>
              </select>
            </label>
            <label>
              Eligibility
              <select [(ngModel)]="editForm.newCustomersOnly">
                <option [ngValue]="false">All customers</option>
                <option [ngValue]="true">New customers only (first order)</option>
              </select>
            </label>
            <label>
              Source type
              <select [(ngModel)]="editForm.sourceType">
                <option [ngValue]="null">— none —</option>
                <option *ngFor="let s of sourceTypes" [ngValue]="s">{{ s }}</option>
              </select>
            </label>
            <label>
              Source name
              <input [(ngModel)]="editForm.sourceName" />
            </label>
            <label>
              Marketing channel
              <select [(ngModel)]="editForm.marketingChannelId">
                <option [ngValue]="null">— none —</option>
                <option *ngFor="let ch of channelOptions(editing.marketingChannelId)" [ngValue]="ch.id">{{ ch.name }} ({{ ch.type }}){{ ch.isActive ? '' : ' – inactive' }}</option>
              </select>
            </label>
          </div>
          <div class="actions">
            <button class="primary" (click)="saveEdit()" [disabled]="editSaving">
              {{ editSaving ? 'Saving…' : 'Save changes' }}
            </button>
            <button class="link" (click)="cancelEdit()">Cancel</button>
            <span class="err" *ngIf="editErr">{{ editErr }}</span>
          </div>
        </div>
      </div>
    </div>
  `,
  styles: [
    `
      .page { padding: 24px; max-width: 1100px; }
      h1 { margin: 0 0 4px; font-size: 22px; }
      .sub { color: var(--text-muted); margin: 0 0 20px; }
      .card .sub { color: #6b6b6b; }
      .card {
        background: #fff; border: 1px solid #e6e6e6; border-radius: 12px;
        padding: 20px; margin-bottom: 20px;
        /* Cards are white, but the global body text colour is near-white (dark
           shell). Set a dark default so headings + table cells are readable. */
        color: #1f2937;
      }
      h2 { font-size: 15px; margin: 0 0 16px; }
      .grid {
        display: grid; grid-template-columns: repeat(3, 1fr);
        gap: 14px;
      }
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
      .ok { color: #1f6f43; font-size: 13px; }
      .err { color: #c0392b; font-size: 13px; }
      .tbl { width: 100%; border-collapse: collapse; font-size: 13px; }
      .tbl th, .tbl td { text-align: left; padding: 10px 8px; border-bottom: 1px solid #eee; }
      .code { font-weight: 700; font-family: monospace; }
      .muted { color: #6b7280; }
      .pill { padding: 2px 10px; border-radius: 999px; font-size: 11px; font-weight: 600; }
      .pill.on { background: #e6f4ec; color: #1f6f43; }
      .pill.off { background: #f0f0f0; color: #888; }
      .hint { font-size: 12px; color: #777; margin: 12px 0 0; }
      .tags { display: flex; flex-wrap: wrap; gap: 4px; margin-top: 4px; }
      .tag { font-size: 10px; font-weight: 600; padding: 1px 6px; border-radius: 6px; font-family: system-ui; }
      .tag.hid { background: #ede9fe; color: #6d28d9; }
      .tag.new { background: #e0edff; color: #0a46b4; }
      .tag.src { background: #f1f5f9; color: #475569; }
      .search-row { display: flex; gap: 8px; }
      .search-row input { flex: 1; }
      .results {
        list-style: none; margin: 10px 0 0; padding: 0;
        border: 1px solid #e6e6e6; border-radius: 8px; overflow: hidden;
        max-width: 480px;
      }
      .results li {
        display: flex; flex-direction: column; gap: 2px;
        padding: 8px 12px; cursor: pointer; font-size: 13px;
        border-bottom: 1px solid #f0f0f0;
      }
      .results li:last-child { border-bottom: none; }
      .results li:hover { background: #f6faf7; }
      .r-name { font-weight: 600; }
      .chips { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 12px; }
      .chip {
        display: inline-flex; align-items: center; gap: 6px;
        background: #e6f4ec; color: #1f6f43;
        font-size: 12px; font-weight: 600;
        padding: 4px 6px 4px 10px; border-radius: 999px;
      }
      .chip-x {
        background: none; border: none; color: #1f6f43;
        cursor: pointer; font-size: 15px; line-height: 1; padding: 0 2px;
      }
      .card-head { display: flex; align-items: center; justify-content: space-between; }
      .row-actions { display: flex; gap: 12px; white-space: nowrap; }
      .overlay {
        position: fixed; inset: 0; background: rgba(0,0,0,0.45);
        display: flex; align-items: center; justify-content: center; z-index: 50; padding: 20px;
      }
      .modal {
        background: #fff; border-radius: 12px; padding: 24px; width: 100%;
        color: #1f2937;
        max-width: 720px; max-height: 90vh; overflow: auto;
      }
      .modal h2 { margin: 0 0 16px; }
    `,
  ],
})
export class CouponsPageComponent implements OnInit {
  coupons: PromoCode[] = [];
  report: PromoCodeReport[] = [];
  loading = true;
  reportLoading = true;
  saving = false;
  successMsg = '';
  errorMsg = '';

  readonly sourceTypes = ['Influencer', 'Salesperson', 'Poster', 'WhatsApp', 'Ad', 'Other'];

  /** Marketing → Channels, so a code's customers roll up to its channel. */
  channels: MarketingChannelLite[] = [];
  channelOptions(currentId: string | null | undefined): MarketingChannelLite[] {
    return this.channels.filter((c) => c.isActive || c.id === currentId);
  }
  channelName(id: string | null | undefined): string | null {
    return (id && this.channels.find((c) => c.id === id)?.name) || null;
  }

  form: CreatePromoCodeRequest = this.blankForm();

  // Personal coupon
  userQuery = '';
  searching = false;
  searchedOnce = false;
  searchResults: UserSearchResult[] = [];
  selectedUsers: UserSearchResult[] = [];
  issuing = false;
  personalMsg = '';
  personalErr = '';
  personal = {
    code: '',
    type: 'PercentDiscount',
    value: 10,
    minOrderAmount: 0,
    expiresAt: '',
  };

  // Edit code modal
  editing: PromoCode | null = null;
  editForm: UpdatePromoCodeRequest = {} as UpdatePromoCodeRequest;
  editExpiresDate = '';
  editSaving = false;
  editErr = '';

  constructor(private svc: CouponsService) {}

  ngOnInit(): void {
    this.load();
    this.loadReport();
    // Fails soft (no marketing permission → no channel picker options).
    this.svc.channels().subscribe({ next: (rows) => (this.channels = rows), error: () => {} });
  }

  private blankForm(): CreatePromoCodeRequest {
    return {
      isActive: false,
      code: '',
      title: '',
      type: 'PercentDiscount',
      value: 10,
      minOrderAmount: 0,
      maxDiscountAmount: null,
      maxTotalRedemptions: null,
      maxPerUser: 1,
      startsAt: null,
      expiresAt: '',
      isHidden: false,
      newCustomersOnly: false,
      sourceType: null,
      sourceName: null,
      marketingChannelId: null,
    };
  }

  load(): void {
    this.loading = true;
    this.svc.list().subscribe({
      next: (rows) => {
        this.coupons = rows;
        this.loading = false;
      },
      error: () => {
        this.loading = false;
      },
    });
  }

  loadReport(): void {
    this.reportLoading = true;
    this.svc.report().subscribe({
      next: (rows) => {
        this.report = rows;
        this.reportLoading = false;
      },
      error: () => {
        this.reportLoading = false;
      },
    });
  }

  create(): void {
    this.successMsg = '';
    this.errorMsg = '';
    if (!this.form.code.trim() || !this.form.expiresAt) {
      this.errorMsg = 'Code and expiry are required.';
      return;
    }
    this.saving = true;
    // Send expiry as end-of-day ISO so the chosen date is fully valid.
    const body: CreatePromoCodeRequest = {
      ...this.form,
      code: this.form.code.trim().toUpperCase(),
      expiresAt: new Date(this.form.expiresAt + 'T23:59:59').toISOString(),
    };
    this.svc.create(body).subscribe({
      next: () => {
        this.saving = false;
        this.successMsg = `Code ${body.code} created.`;
        this.form = this.blankForm();
        this.load();
        this.loadReport();
      },
      error: (e) => {
        this.saving = false;
        this.errorMsg =
          e?.error?.message || e?.error?.error || 'Failed to create code.';
      },
    });
  }

  toggle(c: PromoCode): void {
    this.svc.setActive(c.id, !c.isActive).subscribe({
      next: (updated) => {
        c.isActive = updated.isActive;
      },
    });
  }

  // ── Edit an existing campaign code ──────────────────────────────────────────
  startEdit(c: PromoCode): void {
    this.editErr = '';
    this.editing = c;
    this.editForm = {
      title: c.title,
      type: c.type,
      value: c.value,
      minOrderAmount: c.minOrderAmount,
      maxDiscountAmount: c.maxDiscountAmount,
      maxTotalRedemptions: c.maxTotalRedemptions,
      maxPerUser: c.maxPerUser,
      startsAt: c.startsAt,
      expiresAt: c.expiresAt,
      isHidden: c.isHidden,
      newCustomersOnly: c.newCustomersOnly,
      sourceType: c.sourceType,
      sourceName: c.sourceName,
      marketingChannelId: c.marketingChannelId ?? null,
    };
    // Pre-fill the date input from the stored ISO expiry (YYYY-MM-DD).
    this.editExpiresDate = c.expiresAt ? c.expiresAt.substring(0, 10) : '';
  }

  cancelEdit(): void {
    this.editing = null;
    this.editErr = '';
  }

  saveEdit(): void {
    if (!this.editing) return;
    this.editErr = '';
    this.editSaving = true;
    const body: UpdatePromoCodeRequest = {
      ...this.editForm,
      expiresAt: new Date(this.editExpiresDate + 'T23:59:59').toISOString(),
    };
    this.svc.update(this.editing.id, body).subscribe({
      next: () => {
        this.editSaving = false;
        this.editing = null;
        this.load();
        this.loadReport();
      },
      error: (e) => {
        this.editSaving = false;
        this.editErr =
          e?.error?.message || e?.error?.error || 'Failed to save changes.';
      },
    });
  }

  // ── Export the campaign report as CSV ───────────────────────────────────────
  exportCsv(): void {
    const headers = [
      'Source',
      'Source type',
      'Code',
      'Title',
      'Signups',
      'Orders',
      'Revenue',
      'Discount given',
      'Redemptions',
      'Max redemptions',
      'Hidden',
      'New only',
      'Active',
      'Expires',
    ];
    const esc = (v: unknown) => {
      const s = v == null ? '' : String(v);
      return /[",\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s;
    };
    const rows = this.report.map((r) =>
      [
        r.sourceName ?? '',
        r.sourceType ?? '',
        r.code,
        r.title,
        r.signups,
        r.orders,
        r.revenue,
        r.discountGiven,
        r.redemptions,
        r.maxTotalRedemptions ?? '',
        r.isHidden ? 'Yes' : 'No',
        r.newCustomersOnly ? 'Yes' : 'No',
        r.isActive ? 'Active' : 'Inactive',
        r.expiresAt ? r.expiresAt.substring(0, 10) : '',
      ]
        .map(esc)
        .join(','),
    );
    const csv = [headers.join(','), ...rows].join('\n');
    const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = 'pezvo-campaigns.csv';
    a.click();
    URL.revokeObjectURL(url);
  }

  searchUsers(): void {
    const q = this.userQuery.trim();
    if (!q) return;
    this.searching = true;
    this.searchedOnce = true;
    this.svc.searchUsers(q).subscribe({
      next: (rows) => {
        this.searchResults = rows;
        this.searching = false;
      },
      error: () => {
        this.searchResults = [];
        this.searching = false;
      },
    });
  }

  addUser(u: UserSearchResult): void {
    if (!this.selectedUsers.some((x) => x.id === u.id)) {
      this.selectedUsers = [...this.selectedUsers, u];
    }
  }

  removeUser(id: string): void {
    this.selectedUsers = this.selectedUsers.filter((x) => x.id !== id);
  }

  issuePersonal(): void {
    this.personalMsg = '';
    this.personalErr = '';
    if (!this.selectedUsers.length) {
      this.personalErr = 'Select at least one customer.';
      return;
    }
    if (!this.personal.expiresAt) {
      this.personalErr = 'Expiry is required.';
      return;
    }
    this.issuing = true;
    const code = this.personal.code.trim();
    this.svc
      .issuePersonal({
        userIds: this.selectedUsers.map((u) => u.id),
        code: code || null,
        type: this.personal.type,
        value: this.personal.value,
        minOrderAmount: this.personal.minOrderAmount,
        expiresAt: new Date(this.personal.expiresAt + 'T23:59:59').toISOString(),
      })
      .subscribe({
        next: (res) => {
          this.issuing = false;
          this.personalMsg = `Issued code ${res.code} to ${res.issued} user(s).`;
          this.selectedUsers = [];
          this.personal.code = '';
          this.searchResults = [];
          this.userQuery = '';
          this.searchedOnce = false;
        },
        error: (e) => {
          this.issuing = false;
          this.personalErr =
            e?.error?.message || e?.error?.error || 'Failed to issue coupon.';
        },
      });
  }
}
