import { Component, OnInit, computed, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, Router } from '@angular/router';
import {
  CustomerMatch,
  NewOrderService,
  ServiceOption,
  SlotOption,
} from './new-order.service';

/**
 * New Order (phone) — a caller books a pickup on behalf of a customer.
 * Rider-counts-at-pickup by default, so the fast path is phone → service → slot
 * → address. Opens pre-filled when launched from a callback (?name=&phone=).
 */
@Component({
  selector: 'app-new-order-page',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="page">
      <div class="crumb">Orders › New Order</div>
      <h1>New Order <span class="tag">phone</span></h1>
      <p class="sub">Booking a pickup on behalf of a customer over the phone.</p>

      <div class="cols">
        <div class="left">
          <!-- 1 customer -->
          <div class="card">
            <div class="step"><span class="n">1</span> Customer</div>
            <label class="lbl">Phone number</label>
            <div class="prefix">
              <span class="cc">+91</span>
              <input
                type="tel"
                maxlength="10"
                placeholder="10-digit mobile"
                [(ngModel)]="phone"
                (blur)="lookup()"
              />
            </div>
            <p class="hint" *ngIf="lookupState() === 'found' && match() as m">
              ✓ <b>{{ m.name || 'Existing customer' }}</b>
              — {{ m.orderCount }} order{{ m.orderCount === 1 ? '' : 's' }}
            </p>
            <p class="hint new" *ngIf="lookupState() === 'new'">
              ✨ New customer — will be created on this order.
            </p>
            <label class="lbl mt">Name</label>
            <input type="text" placeholder="Customer name" [(ngModel)]="name" />
          </div>

          <!-- 2 service -->
          <div class="card">
            <div class="step"><span class="n">2</span> Service</div>
            <div class="svc">
              <button
                *ngFor="let s of services()"
                class="schip"
                [class.sel]="serviceIds().includes(s.id)"
                (click)="toggleService(s.id)"
                type="button"
              >
                {{ s.emoji || '🧺' }} {{ s.name }}
              </button>
              <span *ngIf="!services().length" class="hint">Loading services…</span>
            </div>
            <div class="care" *ngIf="careService() as cs">
              <label class="lbl mt">Care level · {{ cs.displayName || cs.name }}</label>
              <div class="svc">
                <button
                  *ngFor="let l of cs.careLevels"
                  type="button"
                  class="schip"
                  [class.sel]="careLevel() === l.code"
                  (click)="careLevel.set(l.code)"
                  [title]="l.benefits || ''"
                >
                  {{ l.name }}
                  <span class="cl-sub" *ngIf="l.fromPrice !== null">from ₹{{ l.fromPrice }}</span>
                  <span class="cl-sub" *ngIf="l.turnaroundHours">· {{ l.turnaroundHours }}h</span>
                </button>
              </div>
              <p class="cl-ben" *ngIf="careLevelInfo() as ci">{{ ci.benefits }}</p>
            </div>
            <div class="toggle" (click)="riderCounts.set(!riderCounts())">
              <span class="sw" [class.on]="riderCounts()"></span>
              <div>
                <div class="t">Rider counts at pickup</div>
                <div class="s">
                  {{ riderCounts()
                    ? 'On — skip item counts; the rider counts at the door.'
                    : 'Off — enter a quantity for an on-call estimate.' }}
                </div>
              </div>
            </div>
            <div class="qty" *ngIf="!riderCounts()">
              <label class="lbl">Approx. item count</label>
              <input type="number" min="1" [(ngModel)]="quantity" />
            </div>
          </div>

          <!-- 3 pickup -->
          <div class="card">
            <div class="step"><span class="n">3</span> Pickup</div>
            <div class="row">
              <button
                type="button"
                class="asap"
                [class.sel]="isUrgent()"
                (click)="toggleAsap()"
              >⚡ ASAP</button>
              <span class="or">or schedule:</span>
              <input type="date" [(ngModel)]="date" (change)="onDateChange()" [min]="today" />
            </div>
            <div class="slots" *ngIf="!isUrgent()">
              <button
                *ngFor="let sl of slots()"
                type="button"
                class="slot"
                [class.sel]="slotId() === sl.id"
                [disabled]="sl.available <= 0"
                (click)="slotId.set(sl.id); isUrgent.set(false)"
              >
                {{ fmt(sl.startTime) }}–{{ fmt(sl.endTime) }}
                <span class="left-c" *ngIf="sl.available > 0">· {{ sl.available }} left</span>
              </button>
              <span *ngIf="!slots().length" class="hint">No slots for this date.</span>
            </div>

            <label class="lbl mt">Pickup address</label>
            <input type="text" placeholder="Flat / house, street, area" [(ngModel)]="line1" />
            <div class="two">
              <input type="text" placeholder="City" [(ngModel)]="city" />
              <input type="text" placeholder="Pincode" maxlength="6" [(ngModel)]="pincode" />
            </div>
          </div>

          <!-- 4 notes -->
          <div class="card">
            <div class="step"><span class="n">4</span> Notes <span class="opt">(optional)</span></div>
            <textarea rows="2" placeholder="e.g. 2 silk sarees — handle with care." [(ngModel)]="notes"></textarea>
          </div>
        </div>

        <!-- summary -->
        <div class="sum">
          <h4>Order summary</h4>
          <div class="srow"><span class="k">Customer</span><span>{{ name || '—' }}</span></div>
          <div class="srow"><span class="k">Phone</span><span>{{ phone ? '+91 ' + phone : '—' }}</span></div>
          <div class="srow"><span class="k">Service</span><span>{{ serviceName() || '—' }}</span></div>
          <div class="srow" *ngIf="careLevelInfo() as ci"><span class="k">Care level</span><span>{{ ci.name }}</span></div>
          <div class="srow"><span class="k">Items</span><span>{{ riderCounts() ? 'Rider counts' : quantity + ' pcs' }}</span></div>
          <div class="srow"><span class="k">Pickup</span><span>{{ pickupLabel() }}</span></div>
          <div class="srow"><span class="k">Address</span><span>{{ city || pincode || '—' }}</span></div>
          <div class="note" *ngIf="riderCounts()">💡 Bill is calculated after the rider counts. Nothing to collect now.</div>
          <button class="cta" [disabled]="!canSubmit() || saving()" (click)="submit()">
            {{ saving() ? 'Creating…' : 'Create order →' }}
          </button>
          <p class="ok" *ngIf="okMsg()">{{ okMsg() }}</p>
          <p class="err" *ngIf="errMsg()">{{ errMsg() }}</p>
        </div>
      </div>
    </div>
  `,
  styles: [
    `
      .page { padding: 24px; max-width: 1040px; }
      .crumb { font-size: 12px; color: #6b7280; }
      h1 { margin: 2px 0 2px; font-size: 22px; color: var(--text); }
      h1 .tag { font-size: 11px; font-weight: 800; background: #eef3ff; color: #044f60; border-radius: 999px; padding: 2px 9px; vertical-align: middle; }
      .sub { color: var(--text-muted); margin: 0 0 18px; }
      .cols { display: grid; grid-template-columns: 1fr 288px; gap: 18px; align-items: start; }
      @media (max-width: 820px) { .cols { grid-template-columns: 1fr; } }
      .card { background: #fff; border: 1px solid #e6e6e6; border-radius: 12px; padding: 15px 16px; margin-bottom: 14px; }
      .step { display: flex; align-items: center; gap: 8px; font-weight: 800; font-size: 14px; color: #1f2937; margin-bottom: 11px; }
      .step .n { width: 22px; height: 22px; border-radius: 7px; background: #044f60; color: #fff; font-size: 11px; display: grid; place-items: center; }
      .opt { font-weight: 500; font-size: 11px; color: #6b7280; }
      .lbl { display: block; font-size: 11px; font-weight: 700; color: #6b7280; text-transform: uppercase; letter-spacing: .03em; margin: 0 0 5px; }
      .lbl.mt { margin-top: 12px; }
      input, textarea, select { width: 100%; padding: 9px 11px; border: 1px solid #d4d4d4; border-radius: 8px; font-size: 14px; color: #1f2937; box-sizing: border-box; }
      textarea { resize: vertical; }
      .prefix { display: flex; align-items: stretch; }
      .prefix .cc { display: grid; place-items: center; padding: 0 11px; border: 1px solid #d4d4d4; border-right: none; border-radius: 8px 0 0 8px; background: #f7f7f5; font-size: 14px; color: #6b7280; }
      .prefix input { border-radius: 0 8px 8px 0; }
      .hint { font-size: 12px; color: #1f7a43; margin: 7px 0 0; }
      .hint.new { color: #8a6d00; }
      .two { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; margin-top: 10px; }
      .svc { display: flex; flex-wrap: wrap; gap: 8px; }
      .schip { font-size: 13px; font-weight: 600; border: 1px solid #e0e0e0; border-radius: 999px; padding: 7px 13px; background: #fff; color: #1f2937; cursor: pointer; }
      .schip.sel { background: #044f60; color: #fff; border-color: #044f60; }
      .cl-sub { font-weight: 500; font-size: 11px; opacity: .75; margin-left: 3px; }
      .cl-ben { font-size: 12px; color: #6b7280; margin: 7px 0 0; }
      .toggle { display: flex; align-items: center; gap: 11px; background: #eef7f1; border: 1px solid #cfe8da; border-radius: 10px; padding: 10px 12px; margin-top: 12px; cursor: pointer; }
      .sw { width: 34px; height: 20px; border-radius: 999px; background: #c8ccd2; position: relative; flex: none; transition: background .15s; }
      .sw.on { background: #1f7a43; }
      .sw::after { content: ''; position: absolute; width: 16px; height: 16px; border-radius: 50%; background: #fff; top: 2px; left: 2px; transition: left .15s; }
      .sw.on::after { left: 16px; }
      .toggle .t { font-size: 13px; font-weight: 700; color: #1f2937; }
      .toggle .s { font-size: 11.5px; color: #6b7280; }
      .qty { margin-top: 12px; max-width: 160px; }
      .row { display: flex; align-items: center; gap: 10px; flex-wrap: wrap; }
      .row input[type="date"] { width: auto; }
      .asap { border: 1px dashed #E3B341; color: #8a6d00; background: #fff; border-radius: 8px; padding: 8px 12px; font-weight: 700; font-size: 13px; cursor: pointer; }
      .asap.sel { background: #E3B341; color: #3a2b00; border-style: solid; }
      .or { font-size: 12px; color: #6b7280; }
      .slots { display: flex; flex-wrap: wrap; gap: 7px; margin-top: 10px; }
      .slot { font-size: 12.5px; border: 1px solid #e0e0e0; border-radius: 8px; padding: 6px 10px; background: #fff; color: #1f2937; cursor: pointer; }
      .slot.sel { background: #044f60; color: #fff; border-color: #044f60; }
      .slot:disabled { opacity: .4; cursor: default; }
      .slot .left-c { color: #6b7280; font-size: 11px; }
      .slot.sel .left-c { color: #cdd8f5; }
      .sum { position: sticky; top: 12px; background: #fff; border: 1px solid #e6e6e6; border-radius: 12px; padding: 16px; }
      .sum h4 { margin: 0 0 10px; font-size: 14px; color: #1f2937; }
      .srow { display: flex; justify-content: space-between; font-size: 13px; padding: 4px 0; color: #1f2937; }
      .srow .k { color: #6b7280; }
      .note { font-size: 12px; color: #6b7280; background: #f7f5ef; border: 1px dashed #e6e1d7; border-radius: 8px; padding: 8px 10px; margin: 10px 0; }
      .cta { width: 100%; margin-top: 10px; background: #044f60; color: #fff; border: none; border-radius: 10px; padding: 12px 0; font-weight: 800; font-size: 14px; cursor: pointer; }
      .cta:disabled { opacity: .5; cursor: default; }
      .ok { color: #1f7a43; font-size: 13px; margin-top: 10px; }
      .err { color: #c0392b; font-size: 13px; margin-top: 10px; }
    `,
  ],
})
export class NewOrderPageComponent implements OnInit {
  phone = '';
  name = '';
  quantity = 5;
  line1 = '';
  city = '';
  pincode = '';
  notes = '';

  serviceIds = signal<string[]>([]);
  riderCounts = signal(true);
  isUrgent = signal(false);
  slotId = signal<string | null>(null);
  services = signal<ServiceOption[]>([]);
  slots = signal<SlotOption[]>([]);
  match = signal<CustomerMatch | null>(null);
  lookupState = signal<'idle' | 'found' | 'new'>('idle');
  saving = signal(false);
  okMsg = signal<string | null>(null);
  errMsg = signal<string | null>(null);

  today = new Date().toISOString().slice(0, 10);
  date = this.today;

  careLevel = signal<string | null>(null);

  /** First chosen service that sells care levels (levels come from GET /api/services). */
  careService = computed(() => {
    const ids = this.serviceIds();
    return (
      this.services().find(
        (s) => ids.includes(s.id) && s.careLevelsEnabled && (s.careLevels?.length ?? 0) > 0
      ) ?? null
    );
  });

  careLevelInfo = computed(() => {
    const cs = this.careService();
    return cs?.careLevels?.find((l) => l.code === this.careLevel()) ?? null;
  });

  /** Pre-select the service's default level when the care service changes. */
  private syncCareLevel(): void {
    const cs = this.careService();
    if (!cs) { this.careLevel.set(null); return; }
    const levels = cs.careLevels ?? [];
    if (levels.some((l) => l.code === this.careLevel())) return;
    this.careLevel.set((levels.find((l) => l.isDefault) ?? levels[0])?.code ?? null);
  }

  serviceName = computed(() => {
    const chosen = this.services().filter((x) => this.serviceIds().includes(x.id));
    return chosen.length
        ? chosen.map((s) => `${s.emoji || '🧺'} ${s.name}`).join(', ')
        : null;
  });

  pickupLabel = computed(() => {
    if (this.isUrgent()) return '⚡ ASAP';
    const sl = this.slots().find((x) => x.id === this.slotId());
    return sl ? `${this.date} · ${this.fmt(sl.startTime)}–${this.fmt(sl.endTime)}` : 'Choose a slot';
  });

  canSubmit = computed(
    () =>
      this.phone.replace(/\D/g, '').length === 10 &&
      this.name.trim().length >= 2 &&
      this.serviceIds().length > 0 &&
      (this.isUrgent() || !!this.slotId()) &&
      this.line1.trim().length > 0 &&
      this.pincode.trim().length >= 5
  );

  constructor(
    private svc: NewOrderService,
    private route: ActivatedRoute,
    private router: Router
  ) {}

  leadId: string | null = null;

  ngOnInit(): void {
    this.svc.getServices().subscribe((s) => {
      this.services.set(s);
      if (s.length && !this.serviceIds().length) this.serviceIds.set([s[0].id]);
      this.syncCareLevel();
    });
    this.onDateChange();

    // Pre-fill from a callback (?name=&phone=).
    const q = this.route.snapshot.queryParamMap;
    this.leadId = q.get('leadId');
    const p = q.get('phone');
    const n = q.get('name');
    if (p) { this.phone = p.replace(/\D/g, '').slice(-10); this.lookup(); }
    if (n) this.name = n;
  }

  fmt(t: string): string {
    // "18:00:00" → "6:00 PM"
    const [h, m] = t.split(':').map(Number);
    const ap = h >= 12 ? 'PM' : 'AM';
    const hh = h % 12 === 0 ? 12 : h % 12;
    return `${hh}:${String(m).padStart(2, '0')} ${ap}`;
  }

  lookup(): void {
    const digits = this.phone.replace(/\D/g, '');
    if (digits.length < 10) { this.lookupState.set('idle'); return; }
    this.svc.searchCustomer(digits).subscribe((m) => {
      if (m) {
        this.match.set(m);
        this.lookupState.set('found');
        if (!this.name.trim() && m.name) this.name = m.name;
      } else {
        this.match.set(null);
        this.lookupState.set('new');
      }
    });
  }

  onDateChange(): void {
    this.slotId.set(null);
    this.svc.getSlots(this.date).subscribe((s) => this.slots.set(s));
  }

  /** Toggle a service in/out of the multi-select. Keeps at least the tapped
   *  one when nothing else is selected. */
  toggleService(id: string): void {
    const cur = this.serviceIds();
    this.serviceIds.set(
      cur.includes(id) ? cur.filter((x) => x !== id) : [...cur, id]
    );
    this.syncCareLevel();
  }

  /** ASAP is a toggle — tapping it again turns it OFF and brings the slots
   *  back. Turning it on clears any chosen slot. */
  toggleAsap(): void {
    const on = !this.isUrgent();
    this.isUrgent.set(on);
    if (on) this.slotId.set(null);
  }

  submit(): void {
    if (!this.canSubmit()) return;
    this.saving.set(true);
    this.okMsg.set(null);
    this.errMsg.set(null);
    // Multiple services are recorded as a note for the rider (the rider-counts
    // path stores the requested service(s) as text). Send serviceId: null and
    // build the note ourselves so all chosen services are captured.
    const chosen = this.services().filter((x) => this.serviceIds().includes(x.id));
    const svcNote = chosen.length
        ? `Services: ${chosen.map((s) => s.name).join(', ')}`
        : '';
    const careLevel = this.careService() ? this.careLevel() : null;
    const combinedNotes =
        [svcNote, this.notes.trim()].filter((p) => p).join('. ') || null;
    this.svc
      .create({
        customerName: this.name.trim(),
        customerPhone: this.phone.replace(/\D/g, ''),
        serviceId: null,
        riderCountsAtPickup: this.riderCounts(),
        items: this.riderCounts()
          ? []
          : [{
              serviceId: this.serviceIds()[0],
              quantity: this.quantity,
              careLevel: this.careService()?.id === this.serviceIds()[0] ? careLevel : null,
            }],
        pickupSlotId: this.isUrgent() ? null : this.slotId(),
        pickupDate: this.isUrgent() ? null : this.date,
        isUrgent: this.isUrgent(),
        addressId: null,
        address: {
          addressLine1: this.line1.trim(),
          addressLine2: null,
          city: this.city.trim(),
          pincode: this.pincode.trim(),
        },
        specialInstructions: combinedNotes,
        leadId: this.leadId,
        careLevel,
      })
      .subscribe({
        next: (o) => {
          this.saving.set(false);
          this.okMsg.set(`✓ Order ${o.orderNumber} created. Redirecting…`);
          setTimeout(() => this.router.navigate(['/orders']), 1200);
        },
        error: (e) => {
          this.saving.set(false);
          this.errMsg.set(e?.error?.message || 'Could not create the order. Please try again.');
        },
      });
  }
}
