import { Component, OnInit, signal, computed, effect } from '@angular/core';
import * as QRCode from 'qrcode';
import { CommonModule, DatePipe } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, RouterLink } from '@angular/router';
import {
  OrdersService, OrderDetail, OrderGarments, GarmentPiece, MISSING_REASONS, orderApiError, DeliverySlotOptions, DeliveryDay,
  AlarmMode, OrderAlarm,
} from './orders.service';
import { PermissionsService } from '../../core/permissions.service';
import { LABEL_SIZES, openLabelWindow, printBagLabel, saveLabelSizeIdx, savedLabelSizeIdx } from '../facility/facility-shared';
import { statusLabel, statusColor, ORDER_TIMELINE_STEPS } from '../../shared/order-status';

interface TimelineEntry {
  status: string;
  label: string;
  at: string | null;
  done: boolean;
  current: boolean;
}

@Component({
  selector: 'app-order-detail',
  standalone: true,
  imports: [CommonModule, FormsModule, RouterLink, DatePipe],
  templateUrl: './order-detail.component.html',
  styleUrl: './order-detail.component.scss',
})
export class OrderDetailComponent implements OnInit {
  order = signal<OrderDetail | null>(null);

  /** Order QR (same code as the bag label): scan it to open this order in Lookup. */
  orderQr = signal<string | null>(null);
  qrBig = signal(false);
  private qrFor = '';
  private qrEffect = effect(() => {
    const id = this.order()?.id;
    if (!id || id === this.qrFor) return;
    this.qrFor = id;
    QRCode.toDataURL(`pezvo:v1:order:${id.replace(/-/g, '').toLowerCase()}`, {
      errorCorrectionLevel: 'M', margin: 1, width: 360,
    }).then(url => this.orderQr.set(url)).catch(() => this.orderQr.set(null));
  });
  loading = signal(true);
  error = signal<string | null>(null);
  garments = signal<OrderGarments | null>(null);

  // ── Missing / lost / return actions ─────────────────────────────
  readonly missingReasons = MISSING_REASONS;
  readonly labelSizes = LABEL_SIZES;
  labelSizeIdx = savedLabelSizeIdx();
  /** Piece id with a request in flight. */
  busyPiece = signal<string | null>(null);
  /** Result line after an action (green ok / red error). */
  actionMsg = signal<{ ok: boolean; text: string } | null>(null);
  /** Open dialog: mark missing or confirm lost, for one piece. */
  dialog = signal<{ kind: 'missing' | 'lost'; piece: GarmentPiece } | null>(null);
  dlgReason = 'cant_find';
  dlgNote = '';
  dlgError = signal<string | null>(null);
  printingBag = signal(false);
  // Delivery time editor
  slotOptions = signal<DeliverySlotOptions | null>(null);
  editingSlot = signal(false);
  slotDay = signal<string | null>(null);
  slotId = signal<string | null>(null);
  slotSaving = signal(false);
  slotError = signal<string | null>(null);

  slotDayObj = computed<DeliveryDay | null>(
    () => this.slotOptions()?.days.find((d) => d.date === this.slotDay()) ?? null
  );

  /** "Mon 22 Dec · 10:00 – 12:00", or null when none chosen. */
  deliveryLabel = computed<string | null>(() => {
    const o = this.order();
    const s = o?.deliverySlot;
    if (!o?.deliveryDate || !s) return null;
    const d = new Date(o.deliveryDate + 'T00:00:00');
    const day = d.toLocaleDateString('en-IN', { weekday: 'short', day: 'numeric', month: 'short' });
    return `${day} · ${s.startTime.slice(0, 5)} – ${s.endTime.slice(0, 5)}`;
  });

  canEditDelivery = computed<boolean>(() => {
    const st = this.order()?.status;
    return !!st && st !== 'Delivered' && st !== 'Cancelled';
  });

  // ── Alarm for this order + test order ───────────────────────────
  readonly alarmModes: AlarmMode[] = ['Normal', 'Silent', 'Off'];
  alarmPick = signal<AlarmMode>('Normal');
  alarmReason = '';
  alarmBusy = signal(false);
  testBusy = signal(false);
  alarmMsg = signal<{ ok: boolean; text: string } | null>(null);
  canStopAlarm = computed(() => this.perms.has('alarms.stop_order'));
  canMarkTest = computed(() => this.perms.has('orders.mark_test'));

  /** "Alarm off · by Ravi · testing the app · 23 Dec, 4:10 PM". */
  alarmHistory = computed<string | null>(() => {
    const a = this.order()?.alarm;
    if (!a || !a.changedAt) return null;
    const label = a.alarmMode === 'Off' ? 'Alarm off' : a.alarmMode === 'Silent' ? 'Silent' : 'Alarm back to normal';
    const when = new Date(a.changedAt).toLocaleString('en-IN', { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' });
    return [label, a.changedBy ? `by ${a.changedBy}` : null, a.reason, when].filter(Boolean).join(' · ');
  });

  private setAlarm(a: OrderAlarm): void {
    const o = this.order();
    if (o) this.order.set({ ...o, alarm: a });
    this.alarmPick.set(a.alarmMode);
  }

  saveAlarm(): void {
    const o = this.order();
    if (!o || this.alarmBusy()) return;
    this.alarmBusy.set(true);
    this.alarmMsg.set(null);
    this.ordersService.setAlarm(o.id, this.alarmPick(), this.alarmReason.trim() || null).subscribe({
      next: (a) => {
        this.alarmBusy.set(false);
        this.alarmReason = '';
        this.setAlarm(a);
        this.alarmMsg.set({ ok: true, text: 'Saved.' });
      },
      error: (e) => {
        this.alarmBusy.set(false);
        this.alarmMsg.set({ ok: false, text: orderApiError(e, 'Could not save the alarm. Try again.') });
      },
    });
  }

  toggleTest(isTest: boolean): void {
    const o = this.order();
    if (!o || this.testBusy()) return;
    this.testBusy.set(true);
    this.alarmMsg.set(null);
    this.ordersService.setTest(o.id, isTest).subscribe({
      next: (a) => {
        this.testBusy.set(false);
        this.setAlarm(a);
        this.alarmMsg.set({ ok: true, text: isTest ? 'Marked as a test order.' : 'No longer a test order.' });
      },
      error: (e) => {
        this.testBusy.set(false);
        // Put the checkbox back by re-setting the same value.
        const cur = this.order();
        if (cur) this.order.set({ ...cur });
        this.alarmMsg.set({ ok: false, text: orderApiError(e, 'Could not save. Try again.') });
      },
    });
  }

  /** Non-null accessor for use in templates where we've already guarded on order(). */
  o = computed<OrderDetail>(() => this.order()!);

  readonly statusLabel = statusLabel;
  readonly statusColor = statusColor;

  constructor(
    private route: ActivatedRoute,
    private ordersService: OrdersService,
    private perms: PermissionsService
  ) {}

  ngOnInit(): void {
    const id = this.route.snapshot.paramMap.get('id');
    if (!id) {
      this.error.set('No order id');
      this.loading.set(false);
      return;
    }
    this.load(id);
  }

  load(id: string): void {
    this.loading.set(true);
    this.error.set(null);
    this.garments.set(null);
    this.loadGarments(id);
    this.ordersService.detail(id).subscribe({
      next: (o) => {
        this.order.set(o);
        if (o.alarm) this.alarmPick.set(o.alarm.alarmMode);
        this.loading.set(false);
      },
      error: (err) => {
        this.error.set(err?.error?.message || 'Failed to load order');
        this.loading.set(false);
      },
    });
  }

  private loadGarments(id: string): void {
    this.ordersService.garments(id).subscribe({
      next: (g) => this.garments.set(g),
      // Orders without garment tags are normal (404): just hide the card.
      error: () => this.garments.set(null),
    });
  }

  private reloadGarments(): void {
    const id = this.order()?.id ?? this.route.snapshot.paramMap.get('id');
    if (id) this.loadGarments(id);
  }

  private say(ok: boolean, text: string) {
    this.actionMsg.set({ ok, text });
  }

  markFound(p: GarmentPiece): void {
    if (this.busyPiece()) return;
    this.busyPiece.set(p.id);
    this.ordersService.markFound(p.id).subscribe({
      next: (r) => {
        this.busyPiece.set(null);
        this.say(true, r.message || `${p.pieceCode} marked found.`);
        this.reloadGarments();
      },
      error: (e) => {
        this.busyPiece.set(null);
        this.say(false, orderApiError(e, 'Could not mark it found. Try again.'));
      },
    });
  }

  markReturned(p: GarmentPiece): void {
    if (this.busyPiece()) return;
    this.busyPiece.set(p.id);
    this.ordersService.markReturned(p.id).subscribe({
      next: () => {
        this.busyPiece.set(null);
        this.say(true, `${p.pieceCode} returned to the customer.`);
        this.reloadGarments();
      },
      error: (e) => {
        this.busyPiece.set(null);
        this.say(false, orderApiError(e, 'Could not save. Try again.'));
      },
    });
  }

  openDialog(kind: 'missing' | 'lost', piece: GarmentPiece): void {
    this.dlgReason = 'cant_find';
    this.dlgNote = '';
    this.dlgError.set(null);
    this.dialog.set({ kind, piece });
  }

  closeDialog(): void {
    if (!this.busyPiece()) this.dialog.set(null);
  }

  submitDialog(): void {
    const d = this.dialog();
    if (!d || this.busyPiece()) return;
    const note = this.dlgNote.trim();
    if (d.kind === 'lost' && !note) {
      this.dlgError.set('Write what you did for the customer, e.g. “Refunded ₹200 to wallet”.');
      return;
    }
    this.busyPiece.set(d.piece.id);
    this.dlgError.set(null);
    const req = d.kind === 'lost'
      ? this.ordersService.confirmLost(d.piece.id, note)
      : this.ordersService.markMissing(d.piece.id, this.dlgReason, note || null);
    req.subscribe({
      next: () => {
        this.busyPiece.set(null);
        this.dialog.set(null);
        this.say(true, d.kind === 'lost'
          ? `${d.piece.pieceCode} closed as lost.`
          : `${d.piece.pieceCode} marked missing. Operators are alerted.`);
        this.reloadGarments();
      },
      error: (e) => {
        this.busyPiece.set(null);
        this.dlgError.set(orderApiError(e, 'Could not save. Try again.'));
      },
    });
  }

  openSlotEditor(): void {
    const o = this.order();
    if (!o) return;
    this.editingSlot.set(true);
    this.slotError.set(null);
    this.slotOptions.set(null);
    this.ordersService.deliverySlots(o.id).subscribe({
      next: (opts) => {
        this.slotOptions.set(opts);
        const day = opts.selectedDate ?? opts.suggested?.date ?? opts.days.find((d) => d.slots.length)?.date ?? null;
        this.slotDay.set(day ? day.slice(0, 10) : null);
        this.slotId.set(opts.selectedSlotId ?? opts.suggested?.slotId ?? null);
      },
      error: (err) => this.slotError.set(err?.error?.message || 'Could not load delivery times'),
    });
  }

  pickDay(date: string): void {
    this.slotDay.set(date);
    this.slotId.set(null);
  }

  saveSlot(clear = false): void {
    const o = this.order();
    if (!o) return;
    const day = clear ? null : this.slotDay();
    const id = clear ? null : this.slotId();
    if (!clear && (!day || !id)) {
      this.slotError.set('Pick a day and a time.');
      return;
    }
    this.slotSaving.set(true);
    this.slotError.set(null);
    this.ordersService.setDeliverySlot(o.id, day, id).subscribe({
      next: (updated) => {
        this.order.set({ ...o, ...updated });
        this.slotSaving.set(false);
        this.editingSlot.set(false);
      },
      error: (err) => {
        this.slotError.set(err?.error?.message || 'Could not save the delivery time');
        this.slotSaving.set(false);
      },
    });
  }

  async printBag(): Promise<void> {
    const o = this.order();
    if (!o || this.printingBag()) return;
    saveLabelSizeIdx(this.labelSizeIdx);
    const win = openLabelWindow(); // before any await, so pop-up blockers allow it
    this.printingBag.set(true);
    this.ordersService.bagLabel(o.id).subscribe({
      next: async (b) => {
        const ok = await printBagLabel(b, LABEL_SIZES[this.labelSizeIdx], win);
        this.printingBag.set(false);
        if (!ok) this.say(false, 'The browser blocked the print window. Allow pop-ups for this site and try again.');
      },
      error: (e) => {
        win?.close();
        this.printingBag.set(false);
        this.say(false, orderApiError(e, 'Could not load the bag label. Try again.'));
      },
    });
  }

  scrollToTags(): void {
    document.getElementById('garment-tags')?.scrollIntoView({ behavior: 'smooth', block: 'start' });
  }

  reasonLabel(code: string | null): string {
    return MISSING_REASONS.find(([c]) => c === code)?.[1] ?? code ?? '';
  }

  plural(n: number, one: string, many: string): string {
    return `${n} ${n === 1 ? one : many}`;
  }

  /**
   * Build the timeline entries from the detail payload. Each step is "done"
   * when we have a concrete timestamp for it — we synthesize per-status
   * timestamps from the flat `pickedUpAt/facilityReceivedAt/...` fields
   * returned by the API.
   */
  timeline = computed<TimelineEntry[]>(() => {
    const o = this.order();
    if (!o) return [];

    // Map each timeline step to the best-available timestamp.
    const tsByStep: Record<string, string | null> = {
      Pending: o.createdAt,
      Confirmed: o.createdAt, // best-effort; confirmed = placed for now
      RiderAssigned:
        o.assignments.find((a) => a.type === 'Pickup')?.assignedAt ?? null,
      PickedUp: o.pickedUpAt,
      InProcess: o.facilityReceivedAt ?? o.processingStartedAt,
      ReadyForDelivery: o.readyAt,
      OutForDelivery: o.outForDeliveryAt,
      Delivered: o.deliveredAt,
    };

    // Determine how far the order has progressed. If cancelled, only show
    // the steps up to where it was cancelled (we don't have a cancel
    // timestamp so we just mark the whole thing as terminal).
    const isCancelled = o.status === 'Cancelled';
    const currentIdx = ORDER_TIMELINE_STEPS.indexOf(o.status);

    return ORDER_TIMELINE_STEPS.map((step, idx) => ({
      status: step,
      label: statusLabel(step),
      at: tsByStep[step],
      done: !isCancelled && idx < currentIdx,
      current: !isCancelled && idx === currentIdx,
    }));
  });

  /** Summed effective discounts for the charges card. */
  totalDiscount = computed<number>(() => {
    const o = this.order();
    if (!o) return 0;
    return o.coinDiscount + o.studentDiscount + o.adminDiscount + (o.couponDiscount ?? 0);
  });

  /** Garment tags card: only when the order is enrolled and has pieces. */
  showGarments = computed<boolean>(() => {
    const g = this.garments();
    return !!g && g.order.enrolled && (g.order.pieces?.length ?? 0) > 0;
  });

  handoverOn = computed<boolean>(() => (this.garments()?.handoverMode ?? 'off') !== 'off');

  /** Active pieces first, voided ones at the bottom. */
  garmentPieces = computed<GarmentPiece[]>(() => {
    const pieces = this.garments()?.order.pieces ?? [];
    const rank = (p: GarmentPiece) => (p.isVoided ? 3 : p.isMissing || p.returnPending ? 0 : p.isLost ? 1 : 2);
    return [...pieces].sort((a, b) => rank(a) - rank(b));
  });

  /** Open missing / lost / to-return counts (summary, or counted from pieces as a fallback). */
  missingCount = computed<number>(() => {
    const g = this.garments()?.order;
    return g?.summary?.missing || (g?.pieces ?? []).filter((p) => p.isMissing && !p.isVoided).length;
  });
  lostCount = computed<number>(() => {
    const g = this.garments()?.order;
    return g?.summary?.lost || (g?.pieces ?? []).filter((p) => p.isLost && !p.isVoided).length;
  });
  returnCount = computed<number>(() => {
    const g = this.garments()?.order;
    return g?.summary?.returnPending || (g?.pieces ?? []).filter((p) => p.returnPending && !p.isVoided).length;
  });

  activeGarmentCount = computed<number>(
    () => (this.garments()?.order.pieces ?? []).filter((p) => !p.isVoided).length
  );

  /** Plain-language summary line from the live (non-voided) pieces. */
  garmentSummary = computed<string>(() => {
    const pieces = (this.garments()?.order.pieces ?? []).filter((p) => !p.isVoided);
    const n = pieces.length;
    const scanned = pieces.filter((p) => p.tagStatus === 'Verified').length;
    const packed = pieces.filter((p) => !!p.packedAt).length;
    const parts = [`${n} tagged`, `${scanned} scanned in`, `${packed} of ${n} packed`];
    if (this.handoverOn()) {
      const handed = pieces.filter((p) => !!p.handedOverAt).length;
      parts.push(`${handed} of ${n} handed over`);
    }
    return parts.join(' · ');
  });
}
