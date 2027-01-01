import { Component, OnInit } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import {
  OfferCatalogService,
  PriceOffer,
  PriceOffersService,
  defaultBadge,
  offerPrice,
} from './price-offers.service';

type Status = 'Live' | 'Scheduled' | 'Ended' | 'Off';

const EMPTY_ID = '00000000-0000-0000-0000-000000000000';

interface PreviewRow {
  item: string;
  cells: { level: string; list: number; price: number; covered: boolean }[];
}

@Component({
  selector: 'app-price-offers-page',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="page">
      <h1>Price offers</h1>
      <p class="sub">
        Dated offers on a service. Customers see the real list price crossed out and the offer price
        (<s>₹22</s> <b class="red">₹16</b>) on Home, Prices, Services and the summary, and the bill charges
        the offer price. Coupons like PEZVO20 apply after it. Offer prices are rounded down to the rupee,
        one offer per item (the lower price wins), and orders keep the price they were booked at.
      </p>

      <div class="card" *ngIf="!loading">
        <div class="card-head">
          <h2>{{ editing ? (isNew ? 'New offer' : 'Edit offer') : 'Offers' }}</h2>
          <button class="primary" *ngIf="!editing" (click)="startNew()">+ New offer</button>
        </div>

        <!-- List -->
        <ng-container *ngIf="!editing">
          <p class="muted" *ngIf="!offers.length">No offers yet. Prices show without a crossed price until you add one.</p>
          <table class="tbl" *ngIf="offers.length">
            <thead>
              <tr><th>Offer</th><th>Service</th><th>Discount</th><th>Dates</th><th>Status</th><th></th></tr>
            </thead>
            <tbody>
              <tr *ngFor="let o of offers">
                <td><b>{{ o.name }}</b><div class="note">{{ scopeText(o) }}</div></td>
                <td>{{ serviceName(o.serviceId) }}</td>
                <td><span class="badge">{{ o.badge || badgeOf(o) }}</span></td>
                <td class="nowrap">{{ o.starts }} → {{ o.ends }}</td>
                <td><span class="pill" [ngClass]="statusOf(o).toLowerCase()">{{ statusOf(o) }}</span></td>
                <td class="row-actions">
                  <button class="link" (click)="edit(o)">Edit</button>
                  <button class="link" (click)="duplicate(o)">Copy</button>
                  <ng-container *ngIf="deleteId !== o.id">
                    <button class="link danger" (click)="deleteId = o.id">Delete</button>
                  </ng-container>
                  <ng-container *ngIf="deleteId === o.id">
                    <span class="muted">Delete?</span>
                    <button class="link danger" (click)="remove(o)" [disabled]="saving">Yes</button>
                    <button class="link" (click)="deleteId = null">No</button>
                  </ng-container>
                </td>
              </tr>
            </tbody>
          </table>
        </ng-container>

        <!-- Form -->
        <ng-container *ngIf="editing as f">
          <div class="grid">
            <label class="wide">
              Offer name (customers see it, e.g. "New Year sale")
              <input [(ngModel)]="f.name" maxlength="60" placeholder="New Year sale" />
            </label>
            <label>
              Service
              <select [(ngModel)]="f.serviceId" (ngModelChange)="onService()">
                <option value="" disabled>Choose a service</option>
                <option *ngFor="let s of services" [value]="s.id">{{ s.name }}</option>
              </select>
            </label>
            <label>
              Discount
              <div class="inline">
                <input type="number" min="1" [(ngModel)]="f.value" />
                <select [(ngModel)]="f.kind">
                  <option value="percent">% off</option>
                  <option value="flat">₹ off per piece</option>
                </select>
              </div>
            </label>
            <label>
              Badge (optional)
              <input [(ngModel)]="f.badge" maxlength="16" [placeholder]="badgeOf(f)" />
            </label>
            <label>
              Starts
              <input type="date" [(ngModel)]="f.starts" />
            </label>
            <label>
              Ends (required, up to 3 months)
              <input type="date" [(ngModel)]="f.ends" />
            </label>
            <label class="check">
              <input type="checkbox" [(ngModel)]="f.active" /> Switched on
            </label>

            <div class="wide" *ngIf="selected?.levels?.length">
              <div class="lbl">Care levels</div>
              <label class="check" *ngFor="let l of selected!.levels">
                <input type="checkbox" [checked]="!f.levels.length || f.levels.includes(l.code)"
                  (change)="toggleLevel(l.code, $any($event.target).checked)" /> {{ l.name }}
              </label>
              <span class="muted small">All ticked = every level.</span>
            </div>

            <div class="wide" *ngIf="selected?.items?.length">
              <div class="lbl">
                Items
                <button class="link small" (click)="f.garmentIds = []">All items</button>
              </div>
              <div class="items">
                <label class="check" *ngFor="let it of selected!.items">
                  <input type="checkbox" [checked]="!f.garmentIds.length || f.garmentIds.includes(it.id)"
                    (change)="toggleItem(it.id, $any($event.target).checked)" /> {{ it.name }}
                </label>
              </div>
            </div>
          </div>

          <div class="preview" *ngIf="preview.length">
            <div class="lbl">What customers will see</div>
            <table class="tbl">
              <thead><tr><th>Item</th><th *ngFor="let c of preview[0].cells">{{ c.level }}</th></tr></thead>
              <tbody>
                <tr *ngFor="let r of preview">
                  <td>{{ r.item }}</td>
                  <td *ngFor="let c of r.cells">
                    <ng-container *ngIf="c.covered && c.price < c.list; else plain">
                      <s class="muted">₹{{ c.list }}</s> <b class="red">₹{{ c.price }}</b>
                    </ng-container>
                    <ng-template #plain>₹{{ c.list }}</ng-template>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>

          <div class="actions">
            <button class="primary" (click)="saveForm()" [disabled]="saving">{{ saving ? 'Saving…' : 'Save offer' }}</button>
            <button class="link" (click)="cancel()">Cancel</button>
            <span class="err" *ngIf="errorMsg">{{ errorMsg }}</span>
          </div>
        </ng-container>

        <div class="actions" *ngIf="!editing && (successMsg || errorMsg)">
          <span class="ok" *ngIf="successMsg">{{ successMsg }}</span>
          <span class="err" *ngIf="errorMsg">{{ errorMsg }}</span>
        </div>
      </div>
      <p class="muted" *ngIf="loading">Loading…</p>
    </div>
  `,
  styles: [
    `
      .page { padding: 24px; max-width: 1100px; }
      h1 { margin: 0 0 4px; font-size: 22px; }
      .sub { color: var(--text-muted); margin: 0 0 20px; max-width: 820px; }
      .card { background: #fff; border: 1px solid #e6e6e6; border-radius: 12px; padding: 20px; margin-bottom: 20px; color: #1f2937; }
      h2 { font-size: 15px; margin: 0; }
      .card-head { display: flex; align-items: center; justify-content: space-between; margin-bottom: 14px; }
      .grid { display: grid; grid-template-columns: repeat(3, 1fr); gap: 14px; }
      .grid .wide { grid-column: 1 / -1; }
      label { display: flex; flex-direction: column; font-size: 12px; color: #555; gap: 4px; }
      label.check { flex-direction: row; align-items: center; gap: 6px; font-size: 13px; color: #1f2937; display: inline-flex; margin-right: 14px; }
      input, select { padding: 8px 10px; border: 1px solid #d4d4d4; border-radius: 8px; font-size: 14px; }
      input[type='checkbox'] { padding: 0; }
      .inline { display: flex; gap: 6px; }
      .inline input { width: 90px; }
      .items { display: flex; flex-wrap: wrap; gap: 6px 0; margin-top: 6px; }
      .lbl { font-size: 13px; font-weight: 600; color: #333; margin-bottom: 6px; display: flex; gap: 10px; align-items: center; }
      .actions { margin-top: 16px; display: flex; align-items: center; gap: 12px; }
      button.primary { background: #044f60; color: #fff; border: none; border-radius: 8px; padding: 10px 18px; font-weight: 600; cursor: pointer; }
      button.primary:disabled { opacity: 0.6; cursor: default; }
      button.link { background: none; border: none; color: #044f60; cursor: pointer; font-weight: 600; padding: 2px 4px; }
      button.link.danger { color: #b42318; }
      .small { font-size: 12px; }
      .ok { color: #1f6f43; font-size: 13px; }
      .err { color: #c0392b; font-size: 13px; }
      .tbl { width: 100%; border-collapse: collapse; font-size: 13px; }
      .tbl th, .tbl td { text-align: left; padding: 9px 8px; border-bottom: 1px solid #eee; vertical-align: top; }
      .note { font-size: 11px; color: #777; margin-top: 2px; }
      .muted { color: #6b7280; }
      .red { color: #c23939; }
      .nowrap { white-space: nowrap; }
      .row-actions { white-space: nowrap; }
      .badge { background: #c23939; color: #fff; border-radius: 999px; padding: 2px 8px; font-size: 11px; font-weight: 700; }
      .pill { padding: 2px 10px; border-radius: 999px; font-size: 11px; font-weight: 600; }
      .pill.live { background: #e6f4ec; color: #1f6f43; }
      .pill.scheduled { background: #e0edff; color: #0a46b4; }
      .pill.ended { background: #f0f0f0; color: #888; }
      .pill.off { background: #fdecea; color: #b42318; }
      .preview { margin-top: 18px; border-top: 1px solid #ececec; padding-top: 14px; }
      @media (max-width: 720px) { .grid { grid-template-columns: 1fr; } }
    `,
  ],
})
export class PriceOffersPageComponent implements OnInit {
  offers: PriceOffer[] = [];
  services: OfferCatalogService[] = [];
  today = '';
  loading = true;
  saving = false;
  editing: PriceOffer | null = null;
  isNew = false;
  deleteId: string | null = null;
  successMsg = '';
  errorMsg = '';

  constructor(private svc: PriceOffersService) {}

  ngOnInit(): void {
    this.load();
  }

  load(): void {
    this.loading = true;
    this.svc.load().subscribe({
      next: (d) => {
        this.offers = d.offers ?? [];
        this.services = d.services ?? [];
        this.today = d.today;
        this.loading = false;
      },
      error: (e) => {
        this.loading = false;
        this.errorMsg = e?.error?.message || 'Could not load offers.';
      },
    });
  }

  get selected(): OfferCatalogService | undefined {
    return this.services.find((s) => s.id === this.editing?.serviceId);
  }

  serviceName(id: string): string {
    return this.services.find((s) => s.id === id)?.name ?? 'Service removed';
  }

  badgeOf(o: Pick<PriceOffer, 'kind' | 'value'>): string {
    return defaultBadge(o);
  }

  statusOf(o: PriceOffer): Status {
    if (!o.active) return 'Off';
    if (this.today && o.ends < this.today) return 'Ended';
    if (this.today && o.starts > this.today) return 'Scheduled';
    return 'Live';
  }

  scopeText(o: PriceOffer): string {
    const s = this.services.find((x) => x.id === o.serviceId);
    const levels = o.levels.length
      ? o.levels.map((c) => s?.levels.find((l) => l.code === c)?.name ?? c).join(', ')
      : 'all levels';
    const items = o.garmentIds.length ? `${o.garmentIds.length} items` : 'all items';
    return `${items} · ${s?.levels.length ? levels : 'one price'}`;
  }

  private blank(): PriceOffer {
    const end = new Date(this.today || new Date().toISOString().slice(0, 10));
    end.setDate(end.getDate() + 14);
    return {
      id: '',
      name: '',
      serviceId: '',
      levels: [],
      garmentIds: [],
      kind: 'percent',
      value: 25,
      starts: this.today,
      ends: end.toISOString().slice(0, 10),
      badge: null,
      active: true,
    };
  }

  startNew(): void {
    this.reset();
    this.isNew = true;
    this.editing = this.blank();
  }

  edit(o: PriceOffer): void {
    this.reset();
    this.isNew = false;
    this.editing = { ...o, levels: [...o.levels], garmentIds: [...o.garmentIds] };
  }

  duplicate(o: PriceOffer): void {
    this.edit(o);
    this.isNew = true;
    this.editing!.id = '';
    this.editing!.name = `${o.name} (copy)`;
  }

  cancel(): void {
    this.editing = null;
    this.errorMsg = '';
  }

  private reset(): void {
    this.successMsg = '';
    this.errorMsg = '';
    this.deleteId = null;
  }

  onService(): void {
    if (!this.editing) return;
    this.editing.levels = [];
    this.editing.garmentIds = [];
  }

  toggleLevel(code: string, on: boolean): void {
    const f = this.editing!;
    const all = this.selected!.levels.map((l) => l.code);
    const current = f.levels.length ? f.levels : all;
    const next = on ? [...new Set([...current, code])] : current.filter((c) => c !== code);
    f.levels = next.length === all.length ? [] : next;
  }

  toggleItem(id: string, on: boolean): void {
    const f = this.editing!;
    const all = this.selected!.items.map((i) => i.id);
    const current = f.garmentIds.length ? f.garmentIds : all;
    const next = on ? [...new Set([...current, id])] : current.filter((c) => c !== id);
    f.garmentIds = next.length === all.length ? [] : next;
  }

  get preview(): PreviewRow[] {
    const f = this.editing;
    const s = this.selected;
    if (!f || !s || !(Number(f.value) > 0)) return [];
    const levels = s.levels.length ? s.levels : [{ code: '', name: 'Price' }];
    return s.items.slice(0, 12).map((it) => ({
      item: it.name,
      cells: levels.map((l) => {
        const list = l.code ? (it.carePrices?.[l.code] ?? it.price) : it.price;
        const covered =
          (!f.garmentIds.length || f.garmentIds.includes(it.id)) &&
          (!l.code || !f.levels.length || f.levels.includes(l.code));
        return { level: l.name, list, price: offerPrice({ kind: f.kind, value: Number(f.value) }, list), covered };
      }),
    }));
  }

  saveForm(): void {
    const f = this.editing!;
    this.errorMsg = '';
    if (!f.name.trim()) return void (this.errorMsg = 'Give the offer a name.');
    if (!f.serviceId) return void (this.errorMsg = 'Choose a service.');
    if (!f.starts || !f.ends) return void (this.errorMsg = 'Every offer needs a start and an end date.');
    if (f.ends < f.starts) return void (this.errorMsg = 'The end date is before the start date.');
    const clean: PriceOffer = {
      ...f,
      // The server gives new offers an id (it expects a GUID, not '').
      id: f.id || EMPTY_ID,
      value: Number(f.value),
      badge: f.badge?.trim() || null,
    };
    const next = this.isNew ? [...this.offers, clean] : this.offers.map((o) => (o.id === f.id ? clean : o));
    this.persist(next, this.isNew ? 'Offer added.' : 'Offer saved.');
  }

  remove(o: PriceOffer): void {
    this.persist(this.offers.filter((x) => x.id !== o.id), 'Offer deleted.');
  }

  private persist(next: PriceOffer[], done: string): void {
    this.saving = true;
    this.svc.save(next).subscribe({
      next: (saved) => {
        this.saving = false;
        this.offers = saved;
        this.editing = null;
        this.deleteId = null;
        this.successMsg = done;
      },
      error: (e) => {
        this.saving = false;
        this.errorMsg = e?.error?.message || 'Could not save. Nothing was changed.';
      },
    });
  }
}
