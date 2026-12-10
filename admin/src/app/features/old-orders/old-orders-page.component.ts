import { Component, OnInit, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import {
  CatalogueService,
  ImportColumns,
  ImportOrder,
  ImportOrderResult,
  ImportOrdersResponse,
  OldOrdersService,
  ParseCsvResponse,
} from './old-orders.service';

interface ItemRow {
  serviceId: string;
  garmentId: string;
  quantity: number;
  price: number | null;
}

/** Fallbacks used until GET /import/columns answers. */
const DEFAULT_COLUMNS: ImportColumns = {
  columns: [
    'order_ref', 'customer_name', 'phone', 'order_date', 'delivered_date', 'status',
    'payment_status', 'payment_method', 'service', 'garment', 'quantity',
    'price_per_piece', 'discount', 'notes', 'address', 'pincode',
  ],
  statuses: ['Delivered', 'Cancelled'],
  paymentStatuses: ['Paid', 'Pending', 'Refunded'],
  paymentMethods: ['Cash', 'UPI', 'Online'],
  maxOrdersPerBatch: 500,
};

const COLUMN_HELP: Record<string, string> = {
  order_ref: 'Old bill / reference number. Rows with the same value form one order. Prevents duplicates on re-upload.',
  customer_name: 'Customer name (at least 2 characters).',
  phone: '10-digit mobile number.',
  order_date: 'Date the order was taken, yyyy-mm-dd (e.g. 2024-03-15).',
  delivered_date: 'Date delivered, yyyy-mm-dd. Optional — defaults to the order date.',
  status: 'Order status.',
  payment_status: 'Payment status.',
  payment_method: 'How the customer paid. Optional.',
  service: 'Service name exactly as in the catalogue (e.g. Dry Clean).',
  garment: 'Garment type under that service. Optional.',
  quantity: 'Number of pieces on this line (1 or more).',
  price_per_piece: 'Price charged per piece. Optional — catalogue price is used when blank.',
  discount: 'Discount in rupees for the whole order. Optional.',
  notes: 'Free text. Optional.',
  address: 'Delivery address. Optional.',
  pincode: 'Pincode. Optional.',
};

/**
 * Old Orders — record orders that pre-date the app, either one at a time from
 * a form or in bulk from a CSV / Excel sheet. Nothing is written by the import
 * flow until "Import" is pressed; the same order_ref is never created twice.
 */
@Component({
  selector: 'app-old-orders-page',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="page">
      <div class="crumb">Orders › Old Orders</div>
      <h1>Old Orders <span class="tag">history</span></h1>
      <p class="sub">
        Add orders completed before the app existed so customer history and reports are complete.
      </p>

      <div class="tabs">
        <button type="button" class="tab" [class.on]="tab() === 'form'" (click)="tab.set('form')">
          ✍️ Add one old order
        </button>
        <button type="button" class="tab" [class.on]="tab() === 'import'" (click)="tab.set('import')">
          📄 Import from CSV / Excel
        </button>
      </div>

      <!-- ── Tab 1: single order form ─────────────────────────────────────── -->
      <ng-container *ngIf="tab() === 'form'">
        <div class="card done" *ngIf="createdResult() as r">
          <h2>✓ Old order saved</h2>
          <p>
            Order <b class="code">{{ r.orderNumber }}</b> was created
            <span *ngIf="r.total != null">for ₹{{ r.total | number: '1.0-2' }}</span>.
          </p>
          <div class="actions">
            <button type="button" class="primary" (click)="resetForm()">Add another</button>
          </div>
        </div>

        <ng-container *ngIf="!createdResult()">
          <div class="card">
            <h2>Customer</h2>
            <div class="grid">
              <label>
                Customer name
                <input type="text" placeholder="Full name" [(ngModel)]="form.customerName" />
              </label>
              <label>
                Phone
                <div class="prefix">
                  <span class="cc">+91</span>
                  <input type="tel" maxlength="10" placeholder="10-digit mobile" [(ngModel)]="form.phone" />
                </div>
              </label>
              <label>
                Old bill / reference no. <span class="opt">(optional)</span>
                <input type="text" placeholder="e.g. BILL-1042" [(ngModel)]="form.orderRef" />
                <span class="help">Saving the same reference twice is refused, so re-entering a bill never duplicates it.</span>
              </label>
            </div>
          </div>

          <div class="card">
            <h2>Order details</h2>
            <div class="grid">
              <label>
                Order date
                <input type="date" [(ngModel)]="form.orderDate" [max]="today" (change)="onOrderDateChange()" />
              </label>
              <label>
                Delivered date <span class="opt">(optional)</span>
                <input type="date" [(ngModel)]="form.deliveredDate" [min]="form.orderDate" [max]="today" />
              </label>
              <label>
                Status
                <select [(ngModel)]="form.status">
                  <option *ngFor="let s of columns().statuses" [value]="s">{{ s }}</option>
                </select>
              </label>
              <label>
                Payment status
                <select [(ngModel)]="form.paymentStatus">
                  <option *ngFor="let s of columns().paymentStatuses" [value]="s">{{ s }}</option>
                </select>
              </label>
              <label>
                Payment method
                <select [(ngModel)]="form.paymentMethod">
                  <option value="">— not recorded —</option>
                  <option *ngFor="let m of columns().paymentMethods" [value]="m">{{ m }}</option>
                </select>
              </label>
              <label>
                Discount (₹) <span class="opt">(optional)</span>
                <input type="number" min="0" step="0.01" placeholder="0" [(ngModel)]="form.discount" />
              </label>
              <label class="span2">
                Address <span class="opt">(optional)</span>
                <input type="text" placeholder="Flat / house, street, area" [(ngModel)]="form.address" />
              </label>
              <label>
                Pincode <span class="opt">(optional)</span>
                <input type="text" maxlength="6" placeholder="Pincode" [(ngModel)]="form.pincode" />
              </label>
              <label class="span3">
                Notes <span class="opt">(optional)</span>
                <textarea rows="2" placeholder="e.g. 2 silk sarees, handled with care." [(ngModel)]="form.notes"></textarea>
              </label>
            </div>
          </div>

          <div class="card">
            <div class="card-head">
              <h2>Items</h2>
              <button type="button" class="link" (click)="addRow()">+ Add line</button>
            </div>
            <p class="hint" *ngIf="!services().length">Loading services…</p>
            <div class="items" *ngIf="services().length">
              <div class="irow head">
                <span>Service</span><span>Garment</span><span>Qty</span><span>Price / pc (₹)</span><span>Line total</span><span></span>
              </div>
              <div class="irow" *ngFor="let row of items; let i = index">
                <select [(ngModel)]="row.serviceId" (ngModelChange)="onServiceChange(row)">
                  <option value="">— choose —</option>
                  <option *ngFor="let s of services()" [value]="s.id">{{ s.emoji || '🧺' }} {{ s.name }}</option>
                </select>
                <select [(ngModel)]="row.garmentId" (ngModelChange)="onGarmentChange(row)" [disabled]="!row.serviceId">
                  <option value="">— any —</option>
                  <option *ngFor="let g of garmentsFor(row.serviceId)" [value]="g.id">{{ g.name }}</option>
                </select>
                <input type="number" min="1" step="1" [(ngModel)]="row.quantity" />
                <input type="number" min="0" step="0.01" [(ngModel)]="row.price" />
                <span class="lt">₹{{ lineTotal(row) | number: '1.0-2' }}</span>
                <button type="button" class="x" (click)="removeRow(i)" [disabled]="items.length === 1" title="Remove line">✕</button>
              </div>
            </div>
            <div class="totals">
              <div><span class="k">Subtotal</span><span>₹{{ subtotal() | number: '1.0-2' }}</span></div>
              <div><span class="k">Discount</span><span>− ₹{{ discountValue() | number: '1.0-2' }}</span></div>
              <div class="grand"><span class="k">Order total</span><span>₹{{ orderTotal() | number: '1.0-2' }}</span></div>
            </div>
          </div>

          <div class="card">
            <ul class="errs" *ngIf="showErrors() && formErrors().length">
              <li *ngFor="let e of formErrors()">{{ e }}</li>
            </ul>
            <div class="actions">
              <button type="button" class="primary" [disabled]="saving()" (click)="submitForm()">
                {{ saving() ? 'Saving…' : 'Save old order' }}
              </button>
              <span class="err" *ngIf="formServerError()">{{ formServerError() }}</span>
            </div>
          </div>
        </ng-container>
      </ng-container>

      <!-- ── Tab 2: bulk import ────────────────────────────────────────────── -->
      <ng-container *ngIf="tab() === 'import'">
        <div class="card">
          <div class="card-head">
            <h2>1. Prepare the file</h2>
            <button type="button" class="link" (click)="downloadSample()" [disabled]="downloading()">
              {{ downloading() ? 'Preparing…' : '⭳ Download sample CSV' }}
            </button>
          </div>
          <p class="sub tight">
            One row per item line. Rows sharing the same <span class="code">order_ref</span> become one order
            with several items; the customer/date/status columns may be left blank on the 2nd+ rows.
            Up to {{ columns().maxOrdersPerBatch }} orders per file.
          </p>
          <table class="tbl cols">
            <thead><tr><th>Column</th><th>Meaning</th><th>Accepted values</th></tr></thead>
            <tbody>
              <tr *ngFor="let c of columns().columns">
                <td class="code">{{ c }}</td>
                <td>{{ help(c) }}</td>
                <td class="muted">{{ accepted(c) }}</td>
              </tr>
            </tbody>
          </table>
          <p class="note">
            Excel users: keep the same column headings; the file is converted on your computer before upload;
            nothing is saved until you press Import.
          </p>
        </div>

        <div class="card">
          <h2>2. Upload</h2>
          <div class="actions">
            <input #fileInput type="file" accept=".csv,.xlsx,.xls" (change)="onFile($event)" [disabled]="busy()" />
            <span class="muted" *ngIf="fileName()">{{ fileName() }}</span>
            <span class="muted" *ngIf="parsing()">Reading file…</span>
            <button type="button" class="link" *ngIf="fileName()" (click)="startOver(fileInput)">Start over</button>
          </div>
          <p class="err" *ngIf="importError()">{{ importError() }}</p>

          <ng-container *ngIf="parsed() as p">
            <div class="summary">
              <span class="pill on">{{ p.orders.length }} order{{ p.orders.length === 1 ? '' : 's' }}</span>
              <span class="pill off">{{ p.rowCount }} row{{ p.rowCount === 1 ? '' : 's' }}</span>
              <span class="pill bad" *ngIf="p.errors.length">{{ p.errors.length }} problem{{ p.errors.length === 1 ? '' : 's' }}</span>
            </div>
            <ul class="errs" *ngIf="p.errors.length">
              <li *ngFor="let e of p.errors">Row {{ e.row }}: {{ e.message }}</li>
            </ul>
            <div class="scroll" *ngIf="p.orders.length">
              <table class="tbl">
                <thead>
                  <tr>
                    <th>Ref</th><th>Customer</th><th>Phone</th><th>Order date</th><th>Status</th>
                    <th>Payment</th><th>Items</th><th>Lines</th>
                  </tr>
                </thead>
                <tbody>
                  <tr *ngFor="let o of p.orders">
                    <td class="code">{{ o.orderRef }}</td>
                    <td>{{ o.customerName }}</td>
                    <td>{{ o.phone }}</td>
                    <td>{{ o.orderDate }}</td>
                    <td>{{ o.status || 'Delivered' }}</td>
                    <td>{{ o.paymentStatus || 'Paid' }}<span class="muted" *ngIf="o.paymentMethod"> · {{ o.paymentMethod }}</span></td>
                    <td>{{ itemCount(o) }}</td>
                    <td class="muted">{{ linesSummary(o) }}</td>
                  </tr>
                </tbody>
              </table>
            </div>
            <p class="muted" *ngIf="!p.orders.length">No complete orders were found in the file. Fix the problems above and upload again.</p>
          </ng-container>
        </div>

        <div class="card" *ngIf="parsed()?.orders?.length">
          <h2>3. Check</h2>
          <p class="sub tight">Validates every order against the catalogue and existing records. Nothing is saved.</p>
          <div class="actions">
            <button type="button" class="primary" [disabled]="busy()" (click)="check()">
              {{ checking() ? 'Checking…' : 'Check ' + parsed()!.orders.length + ' order' + (parsed()!.orders.length === 1 ? '' : 's') }}
            </button>
          </div>
          <ng-container *ngIf="checkResult() as c">
            <div class="summary">
              <span class="pill on">{{ validCount() }} valid</span>
              <span class="pill off">{{ c.skipped }} already imported</span>
              <span class="pill bad">{{ c.failed }} with error{{ c.failed === 1 ? '' : 's' }}</span>
            </div>
            <div class="scroll">
              <table class="tbl">
                <thead><tr><th>Ref</th><th>Result</th><th>Total</th><th>Message</th></tr></thead>
                <tbody>
                  <tr *ngFor="let r of c.results">
                    <td class="code">{{ r.orderRef }}</td>
                    <td><span class="pill" [ngClass]="pillClass(r)">{{ outcomeLabel(r) }}</span></td>
                    <td>{{ r.total != null ? '₹' + (r.total | number: '1.0-2') : '—' }}</td>
                    <td class="muted">{{ r.message || '' }}</td>
                  </tr>
                </tbody>
              </table>
            </div>
          </ng-container>
        </div>

        <div class="card" *ngIf="checkResult()">
          <h2>4. Import</h2>
          <p class="note warn">
            Only orders that passed the check are created. Rows with errors are skipped — fix them in the
            file and upload again. Re-uploading the same file never duplicates: an order_ref that already
            exists is skipped.
          </p>
          <div class="actions" *ngIf="!importResult()">
            <button type="button" class="primary" [disabled]="busy() || validCount() === 0" (click)="doImport()">
              {{ importing() ? 'Importing…' : 'Import ' + validCount() + ' order' + (validCount() === 1 ? '' : 's') }}
            </button>
            <span class="muted" *ngIf="validCount() === 0">Nothing to import.</span>
          </div>
          <ng-container *ngIf="importResult() as r">
            <div class="summary">
              <span class="pill on">{{ r.created }} created</span>
              <span class="pill off">{{ r.skipped }} already imported</span>
              <span class="pill bad">{{ r.failed }} failed</span>
            </div>
            <div class="scroll">
              <table class="tbl">
                <thead><tr><th>Ref</th><th>Result</th><th>Order no.</th><th>Total</th><th>Message</th></tr></thead>
                <tbody>
                  <tr *ngFor="let x of r.results">
                    <td class="code">{{ x.orderRef }}</td>
                    <td><span class="pill" [ngClass]="pillClass(x)">{{ outcomeLabel(x) }}</span></td>
                    <td class="code">{{ x.orderNumber || '—' }}</td>
                    <td>{{ x.total != null ? '₹' + (x.total | number: '1.0-2') : '—' }}</td>
                    <td class="muted">{{ x.message || '' }}</td>
                  </tr>
                </tbody>
              </table>
            </div>
            <div class="actions">
              <button type="button" class="primary" (click)="startOver(fileInput)">Start over</button>
            </div>
          </ng-container>
        </div>
      </ng-container>
    </div>
  `,
  styles: [
    `
      .page { padding: 24px; max-width: 1100px; }
      .crumb { font-size: 12px; color: #6b7280; }
      h1 { margin: 2px 0 2px; font-size: 22px; color: var(--text); }
      h1 .tag { font-size: 11px; font-weight: 800; background: #eef3ff; color: #044f60; border-radius: 999px; padding: 2px 9px; vertical-align: middle; }
      .sub { color: var(--text-muted); margin: 0 0 18px; }
      .sub.tight { margin: 0 0 12px; font-size: 13px; }
      .tabs { display: flex; gap: 8px; margin-bottom: 16px; }
      .tab { border: 1px solid #e0e0e0; background: #fff; color: #1f2937; border-radius: 999px; padding: 8px 14px; font-weight: 600; font-size: 13px; cursor: pointer; }
      .tab.on { background: #044f60; color: #fff; border-color: #044f60; }
      .card { background: #fff; border: 1px solid #e6e6e6; border-radius: 12px; padding: 20px; margin-bottom: 16px; color: #1f2937; }
      .card.done { border-color: #cfe8da; background: #f3faf6; }
      h2 { font-size: 15px; margin: 0 0 14px; }
      .card-head { display: flex; align-items: center; justify-content: space-between; }
      .card-head h2 { margin: 0 0 14px; }
      .grid { display: grid; grid-template-columns: repeat(3, 1fr); gap: 14px; }
      @media (max-width: 820px) { .grid { grid-template-columns: 1fr; } .irow { grid-template-columns: 1fr 1fr; } }
      .span2 { grid-column: span 2; }
      .span3 { grid-column: 1 / -1; }
      label { display: flex; flex-direction: column; font-size: 12px; color: #555; gap: 4px; }
      .opt { color: #6b7280; font-weight: 500; }
      .help { font-size: 11px; color: #777; }
      input, select, textarea { padding: 8px 10px; border: 1px solid #d4d4d4; border-radius: 8px; font-size: 14px; color: #1f2937; box-sizing: border-box; width: 100%; background: #fff; }
      textarea { resize: vertical; }
      .prefix { display: flex; align-items: stretch; }
      .prefix .cc { display: grid; place-items: center; padding: 0 11px; border: 1px solid #d4d4d4; border-right: none; border-radius: 8px 0 0 8px; background: #f7f7f5; font-size: 14px; color: #6b7280; }
      .prefix input { border-radius: 0 8px 8px 0; }
      .items { display: flex; flex-direction: column; gap: 8px; }
      .irow { display: grid; grid-template-columns: 2fr 1.6fr 80px 130px 110px 36px; gap: 8px; align-items: center; }
      .irow.head { font-size: 11px; font-weight: 700; color: #6b7280; text-transform: uppercase; letter-spacing: .03em; }
      .irow .lt { font-size: 13px; font-weight: 600; text-align: right; }
      .x { border: 1px solid #e0e0e0; background: #fff; color: #c0392b; border-radius: 8px; height: 34px; cursor: pointer; }
      .x:disabled { opacity: .35; cursor: default; }
      .totals { margin-top: 14px; margin-left: auto; max-width: 320px; font-size: 13px; }
      .totals > div { display: flex; justify-content: space-between; padding: 4px 0; }
      .totals .k { color: #6b7280; }
      .totals .grand { border-top: 1px solid #eee; margin-top: 4px; padding-top: 8px; font-weight: 800; font-size: 15px; }
      .actions { display: flex; align-items: center; gap: 12px; flex-wrap: wrap; }
      button.primary { background: #044f60; color: #fff; border: none; border-radius: 8px; padding: 10px 18px; font-weight: 600; cursor: pointer; }
      button.primary:disabled { opacity: .6; cursor: default; }
      button.link { background: none; border: none; color: #044f60; cursor: pointer; font-weight: 600; }
      button.link:disabled { opacity: .5; cursor: default; }
      .ok { color: #1f6f43; font-size: 13px; }
      .err { color: #c0392b; font-size: 13px; }
      .hint { font-size: 12px; color: #777; margin: 0; }
      .errs { margin: 0 0 14px; padding: 10px 14px 10px 28px; background: #fdecea; border: 1px solid #f5c6c2; border-radius: 8px; color: #a12b1f; font-size: 13px; }
      .errs li { margin: 2px 0; }
      .note { font-size: 12.5px; color: #6b7280; background: #f7f5ef; border: 1px dashed #e6e1d7; border-radius: 8px; padding: 8px 10px; margin: 12px 0 0; }
      .note.warn { background: #fff8e6; border: 1px solid #f3dc9a; color: #7a5a00; margin: 0 0 14px; }
      .tbl { width: 100%; border-collapse: collapse; font-size: 13px; }
      .tbl th, .tbl td { text-align: left; padding: 9px 8px; border-bottom: 1px solid #eee; vertical-align: top; }
      .tbl.cols td { font-size: 12.5px; }
      .scroll { overflow-x: auto; }
      .code { font-weight: 700; font-family: monospace; }
      .muted { color: #6b7280; }
      .summary { display: flex; gap: 8px; flex-wrap: wrap; margin: 14px 0; }
      .pill { padding: 2px 10px; border-radius: 999px; font-size: 11px; font-weight: 600; white-space: nowrap; }
      .pill.on { background: #e6f4ec; color: #1f6f43; }
      .pill.off { background: #f0f0f0; color: #888; }
      .pill.bad { background: #fdecea; color: #c0392b; }
      input[type="file"] { width: auto; padding: 6px; }
    `,
  ],
})
export class OldOrdersPageComponent implements OnInit {
  tab = signal<'form' | 'import'>('form');

  // ── shared ──────────────────────────────────────────────────────────────────
  services = signal<CatalogueService[]>([]);
  columns = signal<ImportColumns>(DEFAULT_COLUMNS);
  /** Today's calendar date in IST (yyyy-MM-dd). */
  today = OldOrdersPageComponent.istToday();

  // ── form tab ────────────────────────────────────────────────────────────────
  form = this.blankForm();
  items: ItemRow[] = [this.blankRow()];
  saving = signal(false);
  showErrors = signal(false);
  formServerError = signal<string | null>(null);
  createdResult = signal<ImportOrderResult | null>(null);

  // ── import tab ──────────────────────────────────────────────────────────────
  fileName = signal<string | null>(null);
  downloading = signal(false);
  parsing = signal(false);
  parsed = signal<ParseCsvResponse | null>(null);
  checking = signal(false);
  checkResult = signal<ImportOrdersResponse | null>(null);
  importing = signal(false);
  importResult = signal<ImportOrdersResponse | null>(null);
  importError = signal<string | null>(null);

  constructor(private svc: OldOrdersService) {}

  ngOnInit(): void {
    this.svc.getServices().subscribe((s) => this.services.set(s));
    this.svc.getColumns().subscribe({
      next: (c) => {
        this.columns.set({ ...DEFAULT_COLUMNS, ...c });
        // Keep the form's defaults valid against the server's lists.
        if (!c.statuses.includes(this.form.status)) this.form.status = c.statuses[0] ?? 'Delivered';
        if (!c.paymentStatuses.includes(this.form.paymentStatus))
          this.form.paymentStatus = c.paymentStatuses[0] ?? 'Paid';
      },
      error: () => {},
    });
  }

  static istToday(): string {
    // en-CA formats as yyyy-MM-dd; Asia/Kolkata gives the IST calendar date.
    return new Date().toLocaleDateString('en-CA', { timeZone: 'Asia/Kolkata' });
  }

  busy(): boolean {
    return this.parsing() || this.checking() || this.importing();
  }

  // ── form helpers ────────────────────────────────────────────────────────────
  private blankForm() {
    const today = OldOrdersPageComponent.istToday();
    return {
      customerName: '',
      phone: '',
      orderRef: '',
      orderDate: today,
      deliveredDate: today,
      status: 'Delivered',
      paymentStatus: 'Paid',
      paymentMethod: '',
      discount: null as number | null,
      notes: '',
      address: '',
      pincode: '',
    };
  }

  private blankRow(): ItemRow {
    return { serviceId: '', garmentId: '', quantity: 1, price: null };
  }

  resetForm(): void {
    this.form = this.blankForm();
    this.items = [this.blankRow()];
    this.showErrors.set(false);
    this.formServerError.set(null);
    this.createdResult.set(null);
  }

  onOrderDateChange(): void {
    if (!this.form.deliveredDate || this.form.deliveredDate < this.form.orderDate) {
      this.form.deliveredDate = this.form.orderDate;
    }
  }

  addRow(): void {
    this.items.push(this.blankRow());
  }

  removeRow(i: number): void {
    if (this.items.length > 1) this.items.splice(i, 1);
  }

  serviceById(id: string): CatalogueService | undefined {
    return this.services().find((s) => s.id === id);
  }

  garmentsFor(serviceId: string) {
    return this.serviceById(serviceId)?.garmentTypes ?? [];
  }

  onServiceChange(row: ItemRow): void {
    row.garmentId = '';
    const s = this.serviceById(row.serviceId);
    row.price = s ? s.pricePerPiece : null;
  }

  onGarmentChange(row: ItemRow): void {
    const s = this.serviceById(row.serviceId);
    if (!s) return;
    const g = s.garmentTypes.find((x) => x.id === row.garmentId);
    row.price = g?.priceOverride ?? s.pricePerPiece;
  }

  lineTotal(row: ItemRow): number {
    const q = Number(row.quantity) || 0;
    const p = Number(row.price) || 0;
    return q > 0 && p > 0 ? q * p : 0;
  }

  subtotal(): number {
    return this.items.reduce((sum, r) => sum + this.lineTotal(r), 0);
  }

  discountValue(): number {
    const d = Number(this.form.discount);
    return d > 0 ? d : 0;
  }

  orderTotal(): number {
    return Math.max(0, this.subtotal() - this.discountValue());
  }

  /** Mirrors the server's validation so most mistakes are caught before submit. */
  formErrors(): string[] {
    const e: string[] = [];
    const f = this.form;
    if (f.customerName.trim().length < 2) e.push('Customer name must be at least 2 characters.');
    if (f.phone.replace(/\D/g, '').length !== 10) e.push('Phone must be a 10-digit mobile number.');
    if (!f.orderDate) e.push('Order date is required.');
    else if (f.orderDate > this.today) e.push('Order date cannot be in the future.');
    if (f.deliveredDate) {
      if (f.deliveredDate > this.today) e.push('Delivered date cannot be in the future.');
      if (f.orderDate && f.deliveredDate < f.orderDate) e.push('Delivered date cannot be before the order date.');
    }
    if (f.pincode.trim() && !/^\d{6}$/.test(f.pincode.trim())) e.push('Pincode must be 6 digits.');
    const rows = this.items.filter((r) => r.serviceId);
    if (!rows.length) e.push('Add at least one item line with a service.');
    this.items.forEach((r, i) => {
      if (!r.serviceId) return;
      if (!(Number(r.quantity) >= 1) || !Number.isInteger(Number(r.quantity)))
        e.push(`Line ${i + 1}: quantity must be a whole number of 1 or more.`);
      if (r.price != null && Number(r.price) < 0) e.push(`Line ${i + 1}: price cannot be negative.`);
    });
    if (f.discount != null && Number(f.discount) < 0) e.push('Discount cannot be negative.');
    if (this.discountValue() > this.subtotal()) e.push('Discount cannot exceed the subtotal.');
    return e;
  }

  /** ngModel on a cleared number input yields '' or null; treat both as blank. */
  private num(v: unknown): number | null {
    if (v === null || v === undefined || v === '') return null;
    const n = Number(v);
    return Number.isFinite(n) ? n : null;
  }

  submitForm(): void {
    this.showErrors.set(true);
    this.formServerError.set(null);
    if (this.formErrors().length) return;
    const f = this.form;
    const payload: ImportOrder = {
      orderRef: f.orderRef.trim(),
      customerName: f.customerName.trim(),
      phone: f.phone.replace(/\D/g, ''),
      orderDate: f.orderDate,
      deliveredDate: f.deliveredDate || null,
      status: f.status as ImportOrder['status'],
      paymentStatus: f.paymentStatus as ImportOrder['paymentStatus'],
      paymentMethod: (f.paymentMethod || null) as ImportOrder['paymentMethod'],
      discount: this.num(f.discount),
      notes: f.notes.trim() || null,
      address: f.address.trim() || null,
      pincode: f.pincode.trim() || null,
      items: this.items
        .filter((r) => r.serviceId)
        .map((r) => {
          const s = this.serviceById(r.serviceId)!;
          const g = s.garmentTypes.find((x) => x.id === r.garmentId);
          return {
            service: s.name,
            garment: g?.name ?? null,
            quantity: Number(r.quantity),
            pricePerPiece: this.num(r.price),
          };
        }),
    };
    this.saving.set(true);
    this.svc.createHistorical(payload).subscribe({
      next: (r) => {
        this.saving.set(false);
        this.createdResult.set(r);
      },
      error: (err) => {
        this.saving.set(false);
        const msg = err?.error?.message;
        this.formServerError.set(
          msg ||
            (err?.status === 409
              ? 'An order with this reference number already exists.'
              : 'Could not save the order. Please try again.')
        );
      },
    });
  }

  // ── import helpers ──────────────────────────────────────────────────────────
  help(col: string): string {
    return COLUMN_HELP[col] ?? '';
  }

  accepted(col: string): string {
    const c = this.columns();
    switch (col) {
      case 'status': return c.statuses.join(' / ') + ' (blank = ' + (c.statuses[0] ?? 'Delivered') + ')';
      case 'payment_status': return c.paymentStatuses.join(' / ') + ' (blank = ' + (c.paymentStatuses[0] ?? 'Paid') + ')';
      case 'payment_method': return c.paymentMethods.join(' / ') + ' or blank';
      case 'order_date':
      case 'delivered_date': return 'yyyy-mm-dd';
      case 'phone': return '10 digits';
      case 'quantity': return 'whole number ≥ 1';
      case 'price_per_piece':
      case 'discount': return 'amount in ₹';
      case 'pincode': return '6 digits';
      default: return 'text';
    }
  }

  downloadSample(): void {
    this.downloading.set(true);
    this.importError.set(null);
    this.svc.downloadSample().subscribe({
      next: (blob) => {
        this.downloading.set(false);
        const url = URL.createObjectURL(blob);
        const a = document.createElement('a');
        a.href = url;
        a.download = 'pezvo-old-orders-sample.csv';
        a.click();
        URL.revokeObjectURL(url);
      },
      error: () => {
        this.downloading.set(false);
        this.importError.set('Could not download the sample file.');
      },
    });
  }

  startOver(input?: HTMLInputElement): void {
    if (input) input.value = '';
    this.fileName.set(null);
    this.parsed.set(null);
    this.checkResult.set(null);
    this.importResult.set(null);
    this.importError.set(null);
  }

  async onFile(ev: Event): Promise<void> {
    const input = ev.target as HTMLInputElement;
    const file = input.files?.[0];
    this.parsed.set(null);
    this.checkResult.set(null);
    this.importResult.set(null);
    this.importError.set(null);
    if (!file) { this.fileName.set(null); return; }
    this.fileName.set(file.name);
    this.parsing.set(true);
    try {
      const csv = /\.xlsx?$/i.test(file.name) ? await this.excelToCsv(file) : await this.readText(file);
      if (!csv.trim()) throw new Error('The file is empty.');
      this.svc.parseCsv(csv).subscribe({
        next: (p) => {
          this.parsing.set(false);
          this.parsed.set(p);
        },
        error: (err) => {
          this.parsing.set(false);
          this.importError.set(err?.error?.message || 'Could not read the file.');
        },
      });
    } catch (e) {
      this.parsing.set(false);
      this.importError.set((e as Error)?.message || 'Could not read the file.');
    }
  }

  private readText(file: File): Promise<string> {
    return new Promise((resolve, reject) => {
      const r = new FileReader();
      r.onload = () => resolve(String(r.result ?? ''));
      r.onerror = () => reject(new Error('Could not read the file.'));
      r.readAsText(file);
    });
  }

  /**
   * Convert the first sheet of an Excel workbook to CSV text in the browser.
   * SheetJS is lazy-loaded so it stays out of the main bundle. Date cells are
   * emitted as yyyy-mm-dd so the server parser sees the same text as a CSV.
   */
  private async excelToCsv(file: File): Promise<string> {
    const XLSX = await import('xlsx');
    const buf = await file.arrayBuffer();
    const wb = XLSX.read(buf, { type: 'array', cellDates: true, dateNF: 'yyyy-mm-dd' });
    const first = wb.SheetNames[0];
    if (!first) throw new Error('The workbook has no sheets.');
    const ws = wb.Sheets[first];
    // Formatted text (raw:false) so dates honour dateNF; numbers use the cell's
    // display format, which is plain digits for ordinary quantity/price cells.
    const rows = XLSX.utils.sheet_to_json<unknown[]>(ws, {
      header: 1,
      raw: false,
      dateNF: 'yyyy-mm-dd',
      defval: '',
      blankrows: false,
    });
    const esc = (v: unknown): string => {
      let s = v instanceof Date ? v.toLocaleDateString('en-CA') : String(v ?? '').trim();
      // Excel's default short date ("3/15/24") appears when a date cell carried
      // no explicit format; normalise it to yyyy-mm-dd.
      const m = /^(\d{1,2})\/(\d{1,2})\/(\d{2,4})$/.exec(s);
      if (m) {
        const y = m[3].length === 2 ? '20' + m[3] : m[3];
        s = `${y}-${m[1].padStart(2, '0')}-${m[2].padStart(2, '0')}`;
      }
      return /[",\n\r]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s;
    };
    return rows.map((r) => (r as unknown[]).map(esc).join(',')).join('\n');
  }

  itemCount(o: ImportOrder): number {
    return o.items.reduce((n, i) => n + (Number(i.quantity) || 0), 0);
  }

  linesSummary(o: ImportOrder): string {
    const by = new Map<string, number>();
    for (const i of o.items) by.set(i.service, (by.get(i.service) ?? 0) + (Number(i.quantity) || 0));
    return Array.from(by.entries()).map(([s, q]) => `${s} × ${q}`).join(', ');
  }

  validCount(): number {
    return this.checkResult()?.results.filter((r) => r.outcome === 'valid').length ?? 0;
  }

  pillClass(r: ImportOrderResult): string {
    switch (r.outcome) {
      case 'valid':
      case 'created': return 'on';
      case 'skipped': return 'off';
      default: return 'bad';
    }
  }

  outcomeLabel(r: ImportOrderResult): string {
    switch (r.outcome) {
      case 'valid': return 'Valid';
      case 'created': return 'Created';
      case 'skipped': return 'Already imported';
      default: return 'Error';
    }
  }

  check(): void {
    const p = this.parsed();
    if (!p?.orders.length) return;
    this.checking.set(true);
    this.checkResult.set(null);
    this.importResult.set(null);
    this.importError.set(null);
    this.svc.importOrders(p.orders, true).subscribe({
      next: (r) => {
        this.checking.set(false);
        this.checkResult.set(r);
      },
      error: (err) => {
        this.checking.set(false);
        this.importError.set(err?.error?.message || 'The check failed. Please try again.');
      },
    });
  }

  doImport(): void {
    const p = this.parsed();
    const c = this.checkResult();
    if (!p || !c || this.busy()) return;
    const okRefs = new Set(c.results.filter((r) => r.outcome === 'valid').map((r) => r.orderRef));
    const orders = p.orders.filter((o) => okRefs.has(o.orderRef));
    if (!orders.length) return;
    this.importing.set(true);
    this.importError.set(null);
    this.svc.importOrders(orders, false).subscribe({
      next: (r) => {
        this.importing.set(false);
        this.importResult.set(r);
      },
      error: (err) => {
        this.importing.set(false);
        this.importError.set(err?.error?.message || 'The import failed. Nothing may have been saved — run the check again.');
      },
    });
  }
}
