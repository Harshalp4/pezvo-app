import { Component, OnInit, computed, signal } from '@angular/core';
import { CommonModule, DecimalPipe } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import * as QRCode from 'qrcode';
import { PermissionsService } from '../../core/permissions.service';
import { CouponsService, PromoCode } from '../coupons/coupons.service';
import {
  MarketingChannel,
  MarketingService,
  MarketingSpend,
  SaveChannelRequest,
  downloadBlob,
} from './marketing.service';

interface ChannelForm {
  name: string;
  type: string;
  slug: string;
  salespersonName: string;
  note: string;
  promoCodeId: string | null;
  isActive: boolean;
}

/**
 * Marketing → Channels: one row per place customers come from (a Meta ad,
 * a salesperson, a poster run…). Each gets a tracked link + poster-size QR.
 */
@Component({
  selector: 'app-marketing-channels-page',
  standalone: true,
  imports: [CommonModule, FormsModule, RouterLink, DecimalPipe],
  template: `
    <div class="page">
      <header class="top">
        <div>
          <h1>Marketing channels</h1>
          <p class="sub">
            Give every ad, salesperson, poster or society its own link and QR code. Customers who install
            through it are counted in <a routerLink="/marketing/sources">Marketing sources</a>.
          </p>
        </div>
        @if (canManage()) {
          <button class="btn" type="button" (click)="startCreate()">+ New channel</button>
        }
      </header>

      @if (error()) { <p class="err">{{ error() }}</p> }
      @if (loading()) { <p class="muted">Loading…</p> }

      @if (!loading() && !channels().length) {
        <div class="card empty">
          <b>No channels yet.</b>
          <p>Create a channel and share its link or QR to start tracking. Example: “Meta – Diwali ad”, “Salesperson – Ravi”, “Poster – Kalyan station”.</p>
        </div>
      }

      @if (channels().length) {
        <div class="card scroll">
          <table>
            <thead>
              <tr>
                <th>Channel</th>
                <th>Tracked link</th>
                <th>Promo codes</th>
                <th class="num">Clicks (30 days)</th>
                <th>Status</th>
                <th></th>
              </tr>
            </thead>
            <tbody>
              @for (c of channels(); track c.id) {
                <tr [class.off]="!c.isActive">
                  <td>
                    <b>{{ c.name }}</b>
                    <div class="muted">{{ c.type }}@if (c.salespersonName) { · {{ c.salespersonName }} }</div>
                    @if (c.note) { <div class="muted note">{{ c.note }}</div> }
                  </td>
                  <td>
                    <span class="mono">{{ c.trackedLink }}</span>
                    <div class="row-actions">
                      <button class="link" type="button" (click)="copy(c)">{{ copied() === c.id ? 'Copied ✓' : 'Copy' }}</button>
                      <button class="link" type="button" (click)="downloadPng(c)">QR PNG</button>
                      <button class="link" type="button" (click)="downloadSvg(c)">QR SVG</button>
                    </div>
                  </td>
                  <td>
                    @for (p of c.promoCodes; track p.id) { <span class="tag mono">{{ p.code }}</span> }
                    @if (!c.promoCodes.length) { <span class="muted">—</span> }
                  </td>
                  <td class="num">{{ c.clicksLast30Days | number }}</td>
                  <td><span class="pill" [class.on]="c.isActive">{{ c.isActive ? 'Active' : 'Off' }}</span></td>
                  <td class="row-actions">
                    @if (canManage()) {
                      <button class="link" type="button" (click)="startEdit(c)">Edit</button>
                      <button class="link" type="button" (click)="openSpend(c)">Spend</button>
                      <button class="link" type="button" (click)="toggle(c)">{{ c.isActive ? 'Turn off' : 'Turn on' }}</button>
                    }
                  </td>
                </tr>
              }
            </tbody>
          </table>
          <p class="hint">
            Android: the Play Store install is matched exactly. iPhone: Apple shares no install source, so an iPhone
            sign-up is matched to a link opened from the same network in the 48 hours before (“likely”). Customers can
            also pick their salesperson in the app.
          </p>
        </div>
      }

      <!-- Create / edit -->
      @if (editing()) {
        <div class="overlay" (click)="cancel()">
          <div class="modal" (click)="$event.stopPropagation()" role="dialog" aria-modal="true" aria-labelledby="ch-title">
            <h2 id="ch-title">{{ editId() ? 'Edit channel' : 'New channel' }}</h2>
            <div class="grid">
              <label>Name
                <input [(ngModel)]="form.name" maxlength="100" placeholder="Meta – Diwali ad" (ngModelChange)="suggestSlug()" />
              </label>
              <label>Type
                <select [(ngModel)]="form.type">
                  @for (t of types(); track t) { <option [ngValue]="t">{{ t }}</option> }
                </select>
              </label>
              <label>Link name
                @if (editId()) {
                  <input [value]="form.slug" disabled />
                  <small>Fixed after creation — it is printed on posters and QR codes.</small>
                } @else {
                  <input [(ngModel)]="form.slug" maxlength="60" placeholder="meta-diwali" (ngModelChange)="slugTouched = true" />
                  <small>pezvo.in/go/<b>{{ form.slug || '…' }}</b> · a-z, 0-9 and “-”. Can’t be changed later.</small>
                }
              </label>
              @if (form.type === 'Salesperson') {
                <label>Salesperson name (customers see this)
                  <input [(ngModel)]="form.salespersonName" maxlength="100" placeholder="Ravi" />
                </label>
              }
              <label>Link a promo code (optional)
                <select [(ngModel)]="form.promoCodeId">
                  <option [ngValue]="null">— none —</option>
                  @for (p of promos(); track p.id) { <option [ngValue]="p.id">{{ p.code }}{{ p.title ? ' – ' + p.title : '' }}</option> }
                </select>
                <small>Customers who first use this code are credited to this channel.</small>
              </label>
              <label class="wide">Note (optional)
                <input [(ngModel)]="form.note" maxlength="300" placeholder="Phone, poster location, ad set…" />
              </label>
              <label class="check"><input type="checkbox" [(ngModel)]="form.isActive" /> Active</label>
            </div>
            <div class="actions">
              <button class="btn" type="button" (click)="save()" [disabled]="saving()">{{ saving() ? 'Saving…' : 'Save' }}</button>
              <button class="link" type="button" (click)="cancel()">Cancel</button>
              @if (formError()) { <span class="err">{{ formError() }}</span> }
            </div>
          </div>
        </div>
      }

      <!-- Spend per month -->
      @if (spendFor(); as c) {
        <div class="overlay" (click)="spendFor.set(null)">
          <div class="modal" (click)="$event.stopPropagation()" role="dialog" aria-modal="true" aria-labelledby="sp-title">
            <h2 id="sp-title">Spend · {{ c.name }}</h2>
            <p class="muted">Money spent on this channel per month (₹). Used for cost per customer. Enter 0 to remove a month.</p>
            <div class="grid three">
              <label>Month <input type="month" [(ngModel)]="spendMonth" /></label>
              <label>Amount (₹) <input type="number" min="0" [(ngModel)]="spendAmount" /></label>
              <label>Note <input [(ngModel)]="spendNote" maxlength="200" placeholder="Ad budget, salary…" /></label>
            </div>
            <div class="actions">
              <button class="btn" type="button" (click)="saveSpend(c)" [disabled]="saving()">Save month</button>
              @if (formError()) { <span class="err">{{ formError() }}</span> }
            </div>
            @if (spends().length) {
              <table class="spend">
                <thead><tr><th>Month</th><th class="num">Amount</th><th>Note</th><th></th></tr></thead>
                <tbody>
                  @for (s of spends(); track s.id) {
                    <tr>
                      <td>{{ s.month }}</td>
                      <td class="num">₹{{ s.amount | number: '1.0-2' }}</td>
                      <td>{{ s.note || '' }}</td>
                      <td><button class="link" type="button" (click)="editSpend(s)">Edit</button></td>
                    </tr>
                  }
                </tbody>
              </table>
            } @else {
              <p class="muted">No spend recorded yet.</p>
            }
            <div class="actions"><button class="link" type="button" (click)="spendFor.set(null)">Close</button></div>
          </div>
        </div>
      }
    </div>
  `,
  styles: [`
    :host { --ink: #1f2937; --muted: #5b6472; --line: #e5e7eb; --teal: #044f60; }
    .page { padding: 24px 24px 64px; max-width: 1180px; }
    .top { display: flex; justify-content: space-between; align-items: flex-end; gap: 16px; flex-wrap: wrap; margin-bottom: 16px; }
    h1 { margin: 0 0 4px; font-size: 24px; }
    .sub { margin: 0; opacity: .75; max-width: 720px; }
    .sub a { color: inherit; }
    .card { background: #fff; color: var(--ink); border: 1px solid var(--line); border-radius: 14px; padding: 18px 20px; margin-bottom: 16px; }
    .empty p { margin: 6px 0 0; color: var(--muted); }
    .scroll { overflow-x: auto; }
    table { width: 100%; border-collapse: collapse; font-size: 14px; }
    th { text-align: left; font-size: 12px; color: var(--muted); font-weight: 600; padding: 6px 8px; border-bottom: 1px solid var(--line); }
    td { padding: 10px 8px; border-bottom: 1px dashed #eef0f2; vertical-align: top; }
    tr.off td { opacity: .6; }
    .num { text-align: right; font-variant-numeric: tabular-nums; }
    .muted { color: var(--muted); font-size: 12.5px; }
    .note { max-width: 260px; }
    .mono { font-family: ui-monospace, monospace; font-size: 12.5px; }
    .tag { display: inline-block; background: #f1f5f9; border-radius: 6px; padding: 1px 6px; margin: 0 4px 4px 0; }
    .pill { font-size: 11px; font-weight: 700; padding: 2px 9px; border-radius: 999px; background: #f0f0f0; color: #666; }
    .pill.on { background: #e6f4ec; color: #1f6f43; }
    .row-actions { display: flex; gap: 10px; flex-wrap: wrap; white-space: nowrap; }
    .btn { min-height: 38px; padding: 0 16px; border-radius: 9px; background: var(--teal); color: #fff; border: 0; font: inherit; font-weight: 600; cursor: pointer; }
    .btn:disabled { opacity: .6; }
    .link { background: none; border: 0; padding: 0; color: var(--teal); font: inherit; font-size: 13px; font-weight: 600; cursor: pointer; }
    .btn:focus-visible, .link:focus-visible, input:focus-visible, select:focus-visible { outline: 3px solid #9fd3dc; outline-offset: 1px; }
    .hint { font-size: 12.5px; color: var(--muted); margin: 12px 0 0; }
    .err { color: #b42318; font-size: 13px; }
    .overlay { position: fixed; inset: 0; background: rgba(0,0,0,.45); display: flex; align-items: center; justify-content: center; z-index: 50; padding: 20px; }
    .modal { background: #fff; color: var(--ink); border-radius: 14px; padding: 22px 24px; width: 100%; max-width: 680px; max-height: 90vh; overflow: auto; }
    .modal h2 { margin: 0 0 14px; font-size: 18px; }
    .grid { display: grid; grid-template-columns: 1fr 1fr; gap: 14px; }
    .grid.three { grid-template-columns: 1fr 1fr 1.4fr; }
    label { display: flex; flex-direction: column; gap: 4px; font-size: 12.5px; color: #4b5563; font-weight: 600; }
    label small { font-weight: 400; color: var(--muted); }
    label.wide { grid-column: 1 / -1; }
    label.check { flex-direction: row; align-items: center; gap: 8px; }
    input, select { padding: 8px 10px; border: 1px solid #cfd6dc; border-radius: 8px; font: inherit; font-size: 14px; color: var(--ink); background: #fff; }
    .actions { display: flex; align-items: center; gap: 14px; margin-top: 16px; }
    .spend { margin-top: 14px; }
    @media (max-width: 700px) { .grid, .grid.three { grid-template-columns: 1fr; } }
  `],
})
export class MarketingChannelsPageComponent implements OnInit {
  readonly channels = signal<MarketingChannel[]>([]);
  readonly types = signal<string[]>([
    'Meta', 'YouTube', 'Google', 'Instagram influencer', 'Salesperson', 'Poster',
    'Leaflet', 'Society/Building', 'WhatsApp', 'Referral', 'Other',
  ]);
  readonly promos = signal<PromoCode[]>([]);
  readonly loading = signal(true);
  readonly error = signal('');
  readonly copied = signal<string | null>(null);

  readonly editing = signal(false);
  readonly editId = signal<string | null>(null);
  readonly saving = signal(false);
  readonly formError = signal('');
  form: ChannelForm = this.blank();
  slugTouched = false;

  readonly spendFor = signal<MarketingChannel | null>(null);
  readonly spends = signal<MarketingSpend[]>([]);
  spendMonth = '';
  spendAmount: number | null = null;
  spendNote = '';

  readonly canManage = computed(() => this.perms.has('marketing.manage'));

  constructor(
    private svc: MarketingService,
    private coupons: CouponsService,
    private perms: PermissionsService,
  ) {}

  ngOnInit(): void {
    this.load();
    this.svc.meta().subscribe({ next: (m) => m.types?.length && this.types.set(m.types), error: () => {} });
    this.coupons.list().subscribe({ next: (p) => this.promos.set(p.filter((x) => x.isActive)), error: () => {} });
  }

  load(): void {
    this.loading.set(true);
    this.svc.channels().subscribe({
      next: (rows) => { this.channels.set(rows); this.loading.set(false); },
      error: () => { this.loading.set(false); this.error.set('Could not load channels.'); },
    });
  }

  private blank(): ChannelForm {
    return { name: '', type: 'Meta', slug: '', salespersonName: '', note: '', promoCodeId: null, isActive: true };
  }

  startCreate(): void {
    this.form = this.blank();
    this.slugTouched = false;
    this.editId.set(null);
    this.formError.set('');
    this.editing.set(true);
  }

  startEdit(c: MarketingChannel): void {
    this.form = {
      name: c.name, type: c.type, slug: c.slug, salespersonName: c.salespersonName ?? '',
      note: c.note ?? '', promoCodeId: null, isActive: c.isActive,
    };
    this.editId.set(c.id);
    this.formError.set('');
    this.editing.set(true);
  }

  cancel(): void { this.editing.set(false); }

  /** Suggest a link name from the channel name until the admin types one. */
  suggestSlug(): void {
    if (this.editId() || this.slugTouched) return;
    this.form.slug = this.form.name.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 60);
  }

  save(): void {
    const f = this.form;
    if (!f.name.trim()) { this.formError.set('Name is required.'); return; }
    if (f.type === 'Salesperson' && !f.salespersonName.trim()) { this.formError.set('Salesperson name is required.'); return; }
    const slug = f.slug.trim().toLowerCase();
    if (!this.editId() && slug && (!/^[a-z0-9](?:[a-z0-9-]{0,58}[a-z0-9])?$/.test(slug) || /\d{8,}/.test(slug))) {
      this.formError.set('Link name: a-z, 0-9 and “-” only, max 60, no 8+ digits in a row.');
      return;
    }
    const body: SaveChannelRequest = {
      name: f.name.trim(), type: f.type, slug: this.editId() ? null : slug || null,
      salespersonName: f.type === 'Salesperson' ? f.salespersonName.trim() : (f.salespersonName.trim() || null),
      note: f.note.trim() || null, promoCodeId: f.promoCodeId, isActive: f.isActive,
    };
    this.saving.set(true);
    this.formError.set('');
    const id = this.editId();
    (id ? this.svc.update(id, body) : this.svc.create(body)).subscribe({
      next: () => { this.saving.set(false); this.editing.set(false); this.load(); },
      error: (e) => { this.saving.set(false); this.formError.set(e?.error?.message || 'Could not save the channel.'); },
    });
  }

  toggle(c: MarketingChannel): void {
    this.svc.setActive(c.id, !c.isActive).subscribe({
      next: (u) => this.channels.update((list) => list.map((x) => (x.id === u.id ? u : x))),
      error: (e) => this.error.set(e?.error?.message || 'Could not change the status.'),
    });
  }

  async copy(c: MarketingChannel): Promise<void> {
    try {
      await navigator.clipboard.writeText(c.trackedLink);
      this.copied.set(c.id);
      setTimeout(() => this.copied() === c.id && this.copied.set(null), 2000);
    } catch {
      window.prompt('Copy this link', c.trackedLink);
    }
  }

  /** 1024px PNG, high error correction: prints cleanly on A4 posters and leaflets. */
  async downloadPng(c: MarketingChannel): Promise<void> {
    const dataUrl = await QRCode.toDataURL(c.trackedLink, { errorCorrectionLevel: 'H', margin: 4, width: 1024 });
    const blob = await (await fetch(dataUrl)).blob();
    downloadBlob(blob, `pezvo-${c.slug}-qr.png`);
  }

  /** Vector QR for print shops (scales to any size). */
  async downloadSvg(c: MarketingChannel): Promise<void> {
    const svg = await QRCode.toString(c.trackedLink, { type: 'svg', errorCorrectionLevel: 'H', margin: 4, width: 1024 });
    downloadBlob(new Blob([svg], { type: 'image/svg+xml' }), `pezvo-${c.slug}-qr.svg`);
  }

  // ── Spend ──────────────────────────────────────────────────────────────
  openSpend(c: MarketingChannel): void {
    const now = new Date();
    this.spendMonth = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`;
    this.spendAmount = null;
    this.spendNote = '';
    this.formError.set('');
    this.spends.set([]);
    this.spendFor.set(c);
    this.loadSpend(c);
  }

  private loadSpend(c: MarketingChannel): void {
    this.svc.spend(c.id).subscribe({ next: (s) => this.spends.set(s), error: () => this.spends.set([]) });
  }

  editSpend(s: MarketingSpend): void {
    this.spendMonth = s.month;
    this.spendAmount = s.amount;
    this.spendNote = s.note ?? '';
  }

  saveSpend(c: MarketingChannel): void {
    const amount = Number(this.spendAmount ?? 0);
    if (!/^\d{4}-\d{2}$/.test(this.spendMonth)) { this.formError.set('Pick a month.'); return; }
    if (!Number.isFinite(amount) || amount < 0) { this.formError.set('Enter an amount of ₹0 or more.'); return; }
    this.saving.set(true);
    this.formError.set('');
    this.svc.saveSpend(c.id, this.spendMonth, amount, this.spendNote.trim() || null).subscribe({
      next: () => { this.saving.set(false); this.spendAmount = null; this.spendNote = ''; this.loadSpend(c); },
      error: (e) => { this.saving.set(false); this.formError.set(e?.error?.message || 'Could not save spend.'); },
    });
  }
}
