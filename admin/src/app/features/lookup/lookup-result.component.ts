import { Component, EventEmitter, Output, computed, input, signal } from '@angular/core';
import { CommonModule, DatePipe } from '@angular/common';
import { RouterLink } from '@angular/router';
import { LookupPiece, LookupResult } from './lookup.service';
import { statusColor } from '../../shared/order-status';

/** One found lookup: order header, scanned garment, garments, lines, photos, timeline. */
@Component({
  selector: 'app-lookup-result',
  standalone: true,
  imports: [CommonModule, RouterLink, DatePipe],
  templateUrl: './lookup-result.component.html',
  styleUrl: './lookup-result.component.scss',
})
export class LookupResultComponent {
  readonly result = input.required<LookupResult>();
  /** Photo URL to show large. */
  @Output() photo = new EventEmitter<string>();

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
  const rank = (p: LookupPiece) => (p.isMatch ? 0 : p.isVoided ? 2 : 1);
  return [...all].sort((a, b) => rank(a) - rank(b));
}
