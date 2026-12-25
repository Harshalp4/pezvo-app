import { Injectable } from '@angular/core';
import { HttpClient, HttpParams } from '@angular/common/http';
import { Observable, map } from 'rxjs';
import { environment } from '../../../environments/environment';

export interface OrderListItem {
  id: string;
  orderNumber: string;
  status: string;
  facilityStage: string | null;
  paymentStatus: string;
  totalAmount: number;
  itemCount: number;
  customerId: string;
  customerName: string | null;
  customerPhone: string;
  currentRiderName: string | null;
  assignedStoreId: string | null;
  assignedStoreName: string | null;
  isExpressDelivery: boolean;
  isUrgent: boolean;
  source: string;
  createdAt: string;
  /** Test order (left out of reports, rewards and rider pay). */
  isTest?: boolean;
  /** The order's own alarm: Normal | Silent | Off. */
  alarmMode?: AlarmMode;
  customerIsTest?: boolean;
}

export type AlarmMode = 'Normal' | 'Silent' | 'Off';

/** Per-order alarm + test flags (admin order page). */
export interface OrderAlarm {
  alarmMode: AlarmMode;
  isTest: boolean;
  /** What the phones do: ring | silent | off. */
  effectiveAlarm: 'ring' | 'silent' | 'off';
  changedBy: string | null;
  changedAt: string | null;
  reason: string | null;
  customerIsTest: boolean;
  paidOnline: boolean;
  customerId: string;
}

export interface CancelTestOrdersResult {
  cancelled: number;
  skipped: number;
  skippedOrders: string[];
}

export interface OrderStats {
  all: number;
  active: number;
  delivered: number;
  cancelled: number;
}

export interface PagedOrders {
  items: OrderListItem[];
  totalCount: number;
  page: number;
  pageSize: number;
  totalPages: number;
  hasNext: boolean;
  hasPrevious: boolean;
}

export interface OrderListResponse {
  orders: PagedOrders;
  stats: OrderStats;
}

export interface OrderListQuery {
  page?: number;
  pageSize?: number;
  search?: string;
  status?: string;
  storeId?: string;
  range?: '7d' | '30d' | 'month' | 'all' | 'custom';
  from?: string; // ISO, only used when range === 'custom'
  to?: string;   // ISO, only used when range === 'custom'
  /** true = only test orders, false = hide them, undefined = all. */
  test?: boolean;
}

export interface OrderItem {
  id: string;
  serviceName: string;
  garmentTypeName: string | null;
  treatmentName: string | null;
  treatmentMultiplier: number;
  quantity: number;
  pricePerPiece: number;
  subtotal: number;
}

export interface Assignment {
  riderId: string;
  riderName: string | null;
  type: string;
  status: string;
  assignedAt: string;
}

export interface AddressInfo {
  id: string;
  label: string | null;
  addressLine1: string;
  // Flat, wing, building + street (API composes it). Older addresses: line 1 only.
  fullLine1?: string | null;
  addressLine2: string | null;
  city: string;
  pincode: string;
  lat: number | null;
  lng: number | null;
}

export interface SlotInfo {
  id: string;
  date: string;
  startTime: string;
  endTime: string;
}

export interface OrderDetail {
  id: string;
  orderNumber: string;
  status: string;
  paymentStatus: string;
  subTotal: number;
  coinDiscount: number;
  studentDiscount: number;
  adminDiscount: number;
  expressCharge: number;
  totalAmount: number;
  isExpressDelivery: boolean;
  specialInstructions: string | null;
  /** Legacy: coins earned / redeemed on orders from before Pezvo Cash. */
  coinsEarned: number;
  coinsRedeemed: number;
  couponDiscount?: number;
  appliedCouponCode?: string | null;
  /** Pezvo Cash used on this bill (already taken off totalAmount). */
  walletDiscount?: number;
  /** Pezvo Cash cashback credited on delivery. */
  cashbackAmount?: number;
  isGoldenHour?: boolean;
  goldenHourRupees?: number;
  pickupPhotoUrls: string[];
  razorpayOrderId: string | null;
  pickedUpAt: string | null;
  deliveredAt: string | null;
  createdAt: string;
  address: AddressInfo;
  pickupSlot: SlotInfo | null;
  items: OrderItem[];
  assignments: Assignment[];
  facilityInfo: { id: string; name: string } | null;
  facilityStage: string | null;
  facilityReceivedAt: string | null;
  processingStartedAt: string | null;
  readyAt: string | null;
  outForDeliveryAt: string | null;
  deliveryOtp: string | null;
  // Delivery time (newer API; absent on old responses).
  deliveryDate?: string | null;
  deliverySlot?: SlotInfo | null;
  promisedBy?: string | null;
  earliestDeliveryDate?: string | null;
  garmentsReceivedAt?: string | null;
  /** Admin only: alarm + test flags. */
  alarm?: OrderAlarm | null;
}

export interface DeliverySlotOption {
  id: string;
  startTime: string; // "10:00"
  endTime: string;
  available: number;
  isFull: boolean;
  isTooEarly: boolean;
  isEarliest: boolean;
}

export interface DeliveryDay {
  date: string; // "2026-12-22"
  label: string;
  slots: DeliverySlotOption[];
}

export interface DeliverySlotOptions {
  earliestDate: string;
  earliestAt: string | null;
  canChange: boolean;
  reason: string | null;
  selectedDate: string | null;
  selectedSlotId: string | null;
  suggested: { date: string; slotId: string } | null;
  days: DeliveryDay[];
}

export type GarmentTagStatus = 'NotPrinted' | 'Printed' | 'Verified';
export type HandoverMode = 'off' | 'optional' | 'required';

export interface GarmentPiece {
  id: string;
  pieceCode: string;
  parentPieceId: string | null;
  serviceName: string | null;
  garmentTypeName: string | null;
  componentLabel: string | null;
  colour: string | null;
  careNotes: string | null;
  conditionNotes: string | null;
  photoUrls: string[] | null;
  stage: string | null;
  isOnHold: boolean;
  holdReason: string | null;
  tagStatus: GarmentTagStatus;
  tagVerifiedAt: string | null;
  isVoided: boolean;
  voidReason: string | null;
  careLevel: string | null;
  packedAt: string | null;
  packedByName: string | null;
  handedOverAt: string | null;
  handedOverByName: string | null;
  lastActorName: string | null;
  // Missing / lost / manual checks (absent on older servers → normalised in garments()).
  isMissing: boolean;
  missingAt: string | null;
  missingReason: string | null;
  missingReasonLabel: string | null;
  missingNote: string | null;
  missingPhotoUrl: string | null;
  missingByName: string | null;
  foundAt: string | null;
  foundByName: string | null;
  isLost: boolean;
  lostConfirmedAt: string | null;
  lostResolution: string | null;
  packedManually: boolean;
  packedManualReason: string | null;
  handedOverManually: boolean;
  handedOverManualReason: string | null;
  returnPending: boolean;
}

/** Missing reason codes the API accepts, with the label staff see. */
export const MISSING_REASONS: [string, string][] = [
  ['cant_find', "Can't find"],
  ['damaged', 'Damaged in process'],
  ['customer_took', 'Customer took it back'],
  ['other', 'Other'],
];

export interface FoundResult {
  piece: GarmentPiece | null;
  orderId: string | null;
  orderNumber: string | null;
  orderStatus: string | null;
  delivered: boolean;
  message: string | null;
}

export interface BagLabel {
  orderId: string;
  orderNumber: string;
  payload: string;
  customerFirstName: string | null;
  garmentCount: number;
  careKind: string | null;
  careLabel: string | null;
  isExpressDelivery: boolean;
  pickupDate: string | null;
  pickupDateLabel: string | null;
}

export interface MissingItem {
  pieceId: string;
  pieceCode: string;
  label: string | null;
  colour: string | null;
  photoUrl: string | null;
  orderId: string;
  orderNumber: string;
  orderStatus: string | null;
  orderStatusLabel: string | null;
  customerName: string | null;
  customerPhone: string | null;
  state: 'missing' | 'return_pending' | string;
  missingAt: string | null;
  missingReason: string | null;
  missingReasonLabel: string | null;
  missingNote: string | null;
  missingByName: string | null;
  missingPhotoUrl: string | null;
  foundAt: string | null;
}

export interface GarmentSummary {
  expected: number;
  active: number;
  printed: number;
  verified: number;
  released: number;
  onHold: number;
  voided: number;
  packed: number;
  handedOver: number;
  missing: number;
  lost: number;
  returnPending: number;
  packedManually: number;
}

export interface GarmentOrder {
  enrolled: boolean;
  summary: GarmentSummary;
  pieces: GarmentPiece[];
}

export interface OrderGarments {
  order: GarmentOrder;
  handoverMode: HandoverMode;
}

interface ApiEnvelope<T> {
  success: boolean;
  message: string | null;
  data: T;
}

@Injectable({ providedIn: 'root' })
export class OrdersService {
  private readonly base = `${environment.apiBaseUrl}/api/admin/orders`;

  constructor(private http: HttpClient) {}

  list(query: OrderListQuery): Observable<OrderListResponse> {
    let params = new HttpParams();
    if (query.page) params = params.set('page', query.page);
    if (query.pageSize) params = params.set('pageSize', query.pageSize);
    if (query.search) params = params.set('search', query.search);
    if (query.status) params = params.set('status', query.status);
    if (query.storeId) params = params.set('storeId', query.storeId);
    if (query.range) params = params.set('range', query.range);
    if (query.from) params = params.set('from', query.from);
    if (query.to) params = params.set('to', query.to);
    if (query.test !== undefined) params = params.set('test', query.test);

    return this.http
      .get<ApiEnvelope<OrderListResponse>>(this.base, { params })
      .pipe(map((r) => r.data));
  }

  detail(id: string): Observable<OrderDetail> {
    return this.http
      .get<ApiEnvelope<OrderDetail>>(`${this.base}/${id}`)
      .pipe(map((r) => r.data));
  }

  /** Garment tags for an order (read-only). 404 when the order has none. */
  garments(id: string): Observable<OrderGarments> {
    return this.http
      .get<ApiEnvelope<OrderGarments>>(`${this.base}/${id}/garments`)
      .pipe(map((r) => normaliseGarments(r.data)));
  }

  /** Bag label data (QR payload + big order number) for the order's bag. */
  bagLabel(id: string): Observable<BagLabel> {
    return this.http
      .get<ApiEnvelope<BagLabel>>(`${this.base}/${id}/bag-label`)
      .pipe(map((r) => r.data));
  }

  markMissing(pieceId: string, reason: string, note?: string | null): Observable<GarmentPiece> {
    return this.http
      .post<ApiEnvelope<GarmentPiece>>(`${this.base}/garments/${pieceId}/missing`, { reason, note: note || null })
      .pipe(map((r) => r.data));
  }

  markFound(pieceId: string, note?: string | null): Observable<FoundResult> {
    return this.http
      .post<ApiEnvelope<FoundResult>>(`${this.base}/garments/${pieceId}/found`, { note: note || null })
      .pipe(map((r) => ({ ...(r.data ?? ({} as FoundResult)), delivered: !!r.data?.delivered, message: r.data?.message ?? r.message ?? null })));
  }

  confirmLost(pieceId: string, resolution: string): Observable<GarmentPiece> {
    return this.http
      .post<ApiEnvelope<GarmentPiece>>(`${this.base}/garments/${pieceId}/lost`, { resolution })
      .pipe(map((r) => r.data));
  }

  markReturned(pieceId: string): Observable<GarmentPiece> {
    return this.http
      .post<ApiEnvelope<GarmentPiece>>(`${this.base}/garments/${pieceId}/returned`, {})
      .pipe(map((r) => r.data));
  }

  /** Open missing pieces + found-after-delivery pieces waiting to go back. */
  missingItems(): Observable<MissingItem[]> {
    return this.http
      .get<ApiEnvelope<MissingItem[]>>(`${this.base}/missing-items`)
      .pipe(map((r) => (Array.isArray(r.data) ? r.data : [])));
  }

  /** Delivery days + slots for staff (full / too-early ones flagged, still pickable). */
  deliverySlots(id: string): Observable<DeliverySlotOptions> {
    return this.http
      .get<ApiEnvelope<DeliverySlotOptions>>(`${this.base}/${id}/delivery-slots`)
      .pipe(map((r) => r.data));
  }

  /** Set (or with nulls, clear) the delivery time. The customer gets a push. */
  setDeliverySlot(id: string, deliveryDate: string | null, deliverySlotId: string | null): Observable<OrderDetail> {
    return this.http
      .put<ApiEnvelope<OrderDetail>>(`${this.base}/${id}/delivery-slot`, { deliveryDate, deliverySlotId })
      .pipe(map((r) => r.data));
  }

  private readonly controls = `${environment.apiBaseUrl}/api/order-controls`;

  /** Alarm for this order: Normal | Silent | Off (needs alarms.stop_order). */
  setAlarm(id: string, mode: AlarmMode, reason?: string | null): Observable<OrderAlarm> {
    return this.http
      .put<ApiEnvelope<OrderAlarm>>(`${this.controls}/orders/${id}/alarm`, { mode, reason: reason || null })
      .pipe(map((r) => r.data));
  }

  /** Mark / unmark a test order (needs orders.mark_test). */
  setTest(id: string, isTest: boolean): Observable<OrderAlarm> {
    return this.http
      .put<ApiEnvelope<OrderAlarm>>(`${this.controls}/orders/${id}/test`, { isTest })
      .pipe(map((r) => r.data));
  }

  /** Cancel every open test order (needs orders.mark_test + orders.edit). */
  cancelTestOrders(): Observable<CancelTestOrdersResult> {
    return this.http
      .post<ApiEnvelope<CancelTestOrdersResult>>(`${this.controls}/test-orders/cancel`, {})
      .pipe(map((r) => r.data));
  }

  /** Hard-delete an order (clearing dummy/test data). Admin-only. */
  delete(id: string): Observable<boolean> {
    return this.http
      .delete<ApiEnvelope<boolean>>(`${this.base}/${id}`)
      .pipe(map((r) => r.data));
  }
}

/** Fills the missing/lost/manual fields with safe defaults when an older server leaves them out. */
function normaliseGarments(g: OrderGarments): OrderGarments {
  if (!g?.order) return g;
  const sm: any = g.order.summary ?? {};
  return {
    ...g,
    order: {
      ...g.order,
      summary: {
        ...sm,
        missing: sm.missing ?? 0,
        lost: sm.lost ?? 0,
        returnPending: sm.returnPending ?? 0,
        packedManually: sm.packedManually ?? 0,
      },
      pieces: (g.order.pieces ?? []).map((p: any) => ({
        ...p,
        isMissing: !!p.isMissing,
        missingAt: p.missingAt ?? null,
        missingReason: p.missingReason ?? null,
        missingReasonLabel: p.missingReasonLabel ?? null,
        missingNote: p.missingNote ?? null,
        missingPhotoUrl: p.missingPhotoUrl ?? null,
        missingByName: p.missingByName ?? null,
        foundAt: p.foundAt ?? null,
        foundByName: p.foundByName ?? null,
        isLost: !!p.isLost,
        lostConfirmedAt: p.lostConfirmedAt ?? null,
        lostResolution: p.lostResolution ?? null,
        packedManually: !!p.packedManually,
        packedManualReason: p.packedManualReason ?? null,
        handedOverManually: !!p.handedOverManually,
        handedOverManualReason: p.handedOverManualReason ?? null,
        returnPending: !!p.returnPending,
      })),
    },
  };
}

/** Readable API error for staff. */
export function orderApiError(e: any, fallback = 'Something went wrong. Try again.'): string {
  return e?.error?.message || e?.error?.title || fallback;
}
