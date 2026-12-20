import { Component, OnInit, signal, computed } from '@angular/core';
import { CommonModule, DatePipe } from '@angular/common';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { OrdersService, OrderDetail, OrderGarments, GarmentPiece, DeliverySlotOptions, DeliveryDay } from './orders.service';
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
  imports: [CommonModule, RouterLink, DatePipe],
  templateUrl: './order-detail.component.html',
  styleUrl: './order-detail.component.scss',
})
export class OrderDetailComponent implements OnInit {
  order = signal<OrderDetail | null>(null);
  loading = signal(true);
  error = signal<string | null>(null);
  garments = signal<OrderGarments | null>(null);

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

  /** Non-null accessor for use in templates where we've already guarded on order(). */
  o = computed<OrderDetail>(() => this.order()!);

  readonly statusLabel = statusLabel;
  readonly statusColor = statusColor;

  constructor(
    private route: ActivatedRoute,
    private ordersService: OrdersService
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
    this.ordersService.garments(id).subscribe({
      next: (g) => this.garments.set(g),
      // Orders without garment tags are normal (404): just hide the card.
      error: () => this.garments.set(null),
    });
    this.ordersService.detail(id).subscribe({
      next: (o) => {
        this.order.set(o);
        this.loading.set(false);
      },
      error: (err) => {
        this.error.set(err?.error?.message || 'Failed to load order');
        this.loading.set(false);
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
    return o.coinDiscount + o.studentDiscount + o.adminDiscount;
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
    return [...pieces.filter((p) => !p.isVoided), ...pieces.filter((p) => p.isVoided)];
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
