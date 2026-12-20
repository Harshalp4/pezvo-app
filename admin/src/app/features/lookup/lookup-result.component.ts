import { Component, EventEmitter, Output, computed, inject, input, signal } from '@angular/core';
import { CommonModule, DatePipe } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { OrdersService, orderApiError } from '../orders/orders.service';
import { LookupPiece, LookupResult } from './lookup.service';
import { statusColor } from '../../shared/order-status';

/** One found lookup: order header, scanned garment, garments, lines, photos, timeline. */
@Component({
  selector: 'app-lookup-result',
  standalone: true,
  imports: [CommonModule, FormsModule, RouterLink, DatePipe],
  templateUrl: './lookup-result.component.html',
  styleUrl: './lookup-result.component.scss',
})
export class LookupResultComponent {
  readonly result = input.required<LookupResult>();
  /** Photo URL to show large. */
  @Output() photo = new EventEmitter<string>();
  /** A piece was marked found / lost: the page should look the order up again. Carries the result line. */
  @Output() changed = new EventEmitter<string>();

  private orders = inject(OrdersService);
  /** Piece id with a request in flight. */
  readonly busyPiece = signal<string | null>(null);
  /** Piece id whose "Confirm lost" form is open. */
  readonly lostFor = signal<string | null>(null);
  lostNote = '';
  readonly actionError = signal<string | null>(null);

  readonly copied = signal(false);
  readonly statusColor = statusColor;

  readonly order = computed(() => this.result().order);
  readonly match = computed<LookupPiece | null>(() => this.result().pieces.find((p) => p.isMatch) ?? null);
  /** Scanned garment first, then active, voided last. */
  readonly pieces = computed<LookupPiece[]>(() => sortPieces(this.result().pieces));
  readonly activeCount = computed(() => this.result().pieces.filter((p) => !p.isVoided).length);
  readonly summary = computed(() => {
    const active = this.result().pieces.filter((p) => !p.isVoided);
    const n = active.length;
    if (n === 0) return 'Every tag on this order was voided.';
    const s = active.filter((p) => !!p.scannedInAt).length;
    const pk = active.filter((p) => !!p.packedAt).length;
    const h = active.filter((p) => !!p.handedOverAt).length;
    return `${s} of ${n} scanned in · ${pk} of ${n} packed · ${h} of ${n} handed over`;
  });

  markFound(p: LookupPiece) {
    if (this.busyPiece()) return;
    this.busyPiece.set(p.id);
    this.actionError.set(null);
    this.orders.markFound(p.id).subscribe({
      next: (r) => {
        this.busyPiece.set(null);
        this.changed.emit(r.message || `${p.pieceCode} marked found.`);
      },
      error: (e) => {
        this.busyPiece.set(null);
        this.actionError.set(orderApiError(e, 'Could not mark it found. Try again.'));
      },
    });
  }

  openLost(p: LookupPiece) {
    this.lostNote = '';
    this.actionError.set(null);
    this.lostFor.set(this.lostFor() === p.id ? null : p.id);
  }

  confirmLost(p: LookupPiece) {
    const note = this.lostNote.trim();
    if (!note) {
      this.actionError.set('Write what you did for the customer, e.g. “Refunded ₹200 to wallet”.');
      return;
    }
    if (this.busyPiece()) return;
    this.busyPiece.set(p.id);
    this.actionError.set(null);
    this.orders.confirmLost(p.id, note).subscribe({
      next: () => {
        this.busyPiece.set(null);
        this.lostFor.set(null);
        this.changed.emit(`${p.pieceCode} closed as lost.`);
      },
      error: (e) => {
        this.busyPiece.set(null);
        this.actionError.set(orderApiError(e, 'Could not save. Try again.'));
      },
    });
  }

  plural(n: number, one: string, many: string): string {
    return `${n} ${n === 1 ? one : many}`;
  }

  copyNumber() {
    const n = this.order()?.orderNumber;
    if (!n) return;
    navigator.clipboard?.writeText(n).then(() => {
      this.copied.set(true);
      setTimeout(() => this.copied.set(false), 1500);
    }).catch(() => {});
  }

  slot(): string | null {
    const o = this.order();
    if (!o) return null;
    const time = o.slotStart && o.slotEnd ? `${o.slotStart}–${o.slotEnd}` : null;
    if (o.pickupDate) {
      const d = new Date(o.pickupDate + 'T00:00:00');
      const day = d.toLocaleDateString('en-IN', { day: 'numeric', month: 'short' });
      return time ? `${day}, ${time}` : day;
    }
    return time ?? (o.isUrgent ? 'Pickup now (urgent)' : null);
  }

  careLabel(kind: string | null | undefined): string | null {
    return kind === 'express' ? 'Express' : kind === 'premium' ? 'Premium' : null;
  }

  paymentLabel(): string {
    const o = this.order();
    if (!o) return '';
    const paid = o.paymentStatus === 'Captured' ? 'Paid' : o.paymentStatus === 'Pending' ? 'Not paid yet' : o.paymentStatus;
    return o.paymentMethod ? `${paid} · ${o.paymentMethod}` : paid;
  }
}

export function sortPieces(all: LookupPiece[]): LookupPiece[] {
  const rank = (p: LookupPiece) => (p.isMatch ? 0 : p.isVoided ? 3 : p.isMissing || p.returnPending ? 1 : 2);
  return [...all].sort((a, b) => rank(a) - rank(b));
}
