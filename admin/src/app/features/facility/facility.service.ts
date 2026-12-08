import { Injectable } from '@angular/core';
import { HttpClient, HttpHeaders } from '@angular/common/http';
import { Observable, map } from 'rxjs';
import { environment } from '../../../environments/environment';

/** Garment tracking + facility desk. Same API as the ops app (/api/facility). */

export interface Piece {
  id: string;
  pieceCode: string;
  payload: string;
  orderId: string;
  orderNumber: string;
  orderItemId: string | null;
  parentPieceId: string | null;
  seq: number;
  serviceName: string;
  garmentTypeName: string | null;
  route: string;
  routeLabel: string;
  routeAbbrev: string;
  description: string | null;
  componentLabel: string | null;
  colour: string | null;
  careNotes: string | null;
  conditionNotes: string | null;
  photoUrls: string[];
  stage: string;
  location: string | null;
  isOnHold: boolean;
  holdReason: string | null;
  reworkCount: number;
  tagStatus: 'NotPrinted' | 'Printed' | 'Verified';
  printCount: number;
  tagVerifiedAt: string | null;
  releasedAt: string | null;
  isVoided: boolean;
  voidReason: string | null;
  createdAt: string;
  lastEventAt: string | null;
  lastActorName: string | null;
  nextSteps: string[];
}

export interface GarmentLine {
  orderItemId: string;
  label: string;
  serviceName: string;
  route: string;
  quantity: number;
  activePieces: number;
  serviceId: string;
  garmentTypeId: string | null;
  serviceTreatmentId: string | null;
  garmentTypeName: string | null;
  pricePerPiece: number;
}

export interface Discrepancy {
  id: string;
  orderItemId: string | null;
  itemLabel: string;
  booked: number;
  received: number;
  note: string | null;
  isResolved: boolean;
  resolution: string | null;
  resolutionNote: string | null;
  createdAt: string;
}

export interface GarmentOrder {
  orderId: string;
  orderNumber: string;
  orderStatus: string;
  facilityStage: string | null;
  mode: 'off' | 'optional' | 'required';
  enrolled: boolean;
  canEnrol: boolean;
  cannotEnrolReason: string | null;
  isAwaitingCount: boolean;
  countCheckedAt: string | null;
  lines: GarmentLine[];
  discrepancies: Discrepancy[];
  pieces: Piece[];
  summary: { expected: number; active: number; printed: number; verified: number; released: number; onHold: number; voided: number };
  releaseBlockers: string[];
  canRelease: boolean;
}

export interface PieceEvent {
  id: string;
  type: string;
  fromStage: string | null;
  toStage: string | null;
  actorName: string | null;
  location: string | null;
  createdAt: string;
  reason: string | null;
  details: string | null;
}

export interface PieceDetail {
  piece: Piece;
  events: PieceEvent[];
  components: Piece[];
}

export interface ScanResult {
  kind: 'piece' | 'order' | 'unsupported' | 'invalid' | 'not_found';
  message: string;
  piece: Piece | null;
  orderId: string | null;
  orderNumber: string | null;
}

export interface VerifyResult {
  outcome: 'verified' | 'already' | 'wrong_order' | 'not_found' | 'voided' | 'invalid' | 'not_a_tag';
  message: string;
  piece: Piece | null;
  order: GarmentOrder | null;
}

export interface FacilityOrder {
  id: string;
  orderNumber: string;
  customerName: string;
  garmentCount: number;
  isAwaitingCount: boolean;
  garmentTrackingEnabled: boolean;
  serviceNames: string[];
  status: string; // PickedUp | AtFacility | Washing | Ironing | Ready | …
  statusUpdatedAt: string;
  specialInstructions: string | null;
  isExpressDelivery: boolean;
  isUrgent: boolean;
}

export interface FacilityOrderDetail {
  id: string;
  orderNumber: string;
  status: string;
  customerName?: string;
  customerPhone?: string;
  specialInstructions?: string | null;
  facilityNotes?: string | null;
  isAwaitingCount: boolean;
  garmentTrackingEnabled?: boolean;
  items: { serviceName: string; garmentTypeName: string; quantity: number }[];
}

export interface CatalogService {
  id: string;
  name: string;
  category: string;
  pricePerPiece: number;
  garmentTypes: { id: string; name: string; priceOverride: number | null }[];
}

export interface BillLine {
  serviceId: string;
  garmentTypeId: string | null;
  serviceTreatmentId: string | null;
  quantity: number;
}

/** A fresh key per user action; a retry of the same action reuses it. */
export function newIdempotencyKey(): string {
  const a = new Uint8Array(12);
  crypto.getRandomValues(a);
  return Array.from(a, (b) => b.toString(16).padStart(2, '0')).join('');
}

@Injectable({ providedIn: 'root' })
export class FacilityService {
  private base = `${environment.apiBaseUrl}/api/facility`;
  constructor(private http: HttpClient) {}

  private data<T>() {
    return map((r: any) => r.data as T);
  }

  // ── Queue / handover ──
  orders(): Observable<FacilityOrder[]> {
    return this.http.get(`${this.base}/orders`).pipe(this.data<FacilityOrder[]>());
  }
  orderDetail(id: string): Observable<FacilityOrderDetail> {
    return this.http.get(`${this.base}/orders/${id}`).pipe(this.data<FacilityOrderDetail>());
  }
  verifyDrop(otp: string): Observable<FacilityOrderDetail> {
    return this.http.post(`${this.base}/drop/verify`, { otp }).pipe(this.data<FacilityOrderDetail>());
  }
  acceptIntake(id: string, notes?: string): Observable<unknown> {
    return this.http.post(`${this.base}/orders/${id}/accept-intake`, { notes: notes || null });
  }
  setStage(id: string, status: string): Observable<unknown> {
    return this.http.patch(`${this.base}/orders/${id}/status`, { status });
  }
  updateBill(id: string, items: BillLine[]): Observable<unknown> {
    return this.http.patch(`${this.base}/orders/${id}/items`, { items });
  }
  catalog(): Observable<CatalogService[]> {
    return this.http.get(`${environment.apiBaseUrl}/api/services`).pipe(this.data<CatalogService[]>());
  }

  // ── Garments ──
  garments(orderId: string): Observable<GarmentOrder> {
    return this.http.get(`${this.base}/orders/${orderId}/garments`).pipe(this.data<GarmentOrder>());
  }
  recordCount(orderId: string, received: Record<string, number>, note: string): Observable<GarmentOrder> {
    return this.http
      .post(`${this.base}/orders/${orderId}/garments/count`, {
        lines: Object.entries(received).map(([orderItemId, r]) => ({ orderItemId, received: r })),
        note: note || null,
      })
      .pipe(this.data<GarmentOrder>());
  }
  resolveDiscrepancy(id: string, resolution: string, note: string): Observable<GarmentOrder> {
    return this.http
      .post(`${this.base}/garments/discrepancies/${id}/resolve`, { resolution, note })
      .pipe(this.data<GarmentOrder>());
  }
  generate(orderId: string): Observable<GarmentOrder> {
    return this.http.post(`${this.base}/orders/${orderId}/garments/generate`, {}).pipe(this.data<GarmentOrder>());
  }
  piece(id: string): Observable<PieceDetail> {
    return this.http.get(`${this.base}/garments/${id}`).pipe(this.data<PieceDetail>());
  }
  updatePiece(id: string, body: Partial<Pick<Piece, 'description' | 'colour' | 'careNotes' | 'conditionNotes'>>): Observable<Piece> {
    return this.http.patch(`${this.base}/garments/${id}`, body).pipe(this.data<Piece>());
  }
  addComponent(id: string, label: string): Observable<Piece> {
    return this.http.post(`${this.base}/garments/${id}/components`, { label }).pipe(this.data<Piece>());
  }
  voidPiece(id: string, reason: string): Observable<Piece> {
    return this.http.post(`${this.base}/garments/${id}/void`, { reason }).pipe(this.data<Piece>());
  }
  addPhoto(id: string, file: File): Observable<Piece> {
    const form = new FormData();
    form.append('photo', file, file.name);
    return this.http.post(`${this.base}/garments/${id}/photos`, form).pipe(this.data<Piece>());
  }
  recordPrint(pieceIds: string[], submitted: boolean, key: string, reason?: string, error?: string): Observable<Piece[]> {
    return this.http
      .post(
        `${this.base}/garments/print`,
        { pieceIds, outcome: submitted ? 'submitted' : 'failed', adapter: 'browser-print', reason: reason || null, error: error || null },
        { headers: new HttpHeaders({ 'Idempotency-Key': key }) },
      )
      .pipe(this.data<Piece[]>());
  }
  verifyTag(orderId: string, code: string, key: string): Observable<VerifyResult> {
    return this.http
      .post(
        `${this.base}/orders/${orderId}/garments/verify-tag`,
        { code, clientAt: new Date().toISOString() },
        { headers: new HttpHeaders({ 'Idempotency-Key': key }) },
      )
      .pipe(this.data<VerifyResult>());
  }
  release(orderId: string): Observable<GarmentOrder> {
    return this.http.post(`${this.base}/orders/${orderId}/garments/release`, {}).pipe(this.data<GarmentOrder>());
  }
  scan(code: string): Observable<ScanResult> {
    return this.http.post(`${this.base}/scan`, { code }).pipe(this.data<ScanResult>());
  }
}

export function apiError(e: any, fallback = 'Something went wrong'): string {
  if (e?.status === 0) return 'Cannot reach the server. Check the internet connection.';
  return e?.error?.message || fallback;
}

export function tagLabel(p: Piece): { text: string; cls: string } {
  if (p.isVoided) return { text: 'Voided', cls: 'muted' };
  if (p.isOnHold) return { text: 'On hold', cls: 'red' };
  if (p.stage !== 'Registered') return p.tagStatus === 'Verified' ? { text: 'In processing', cls: 'teal' } : { text: 'Rescan tag', cls: 'amber' };
  if (p.tagStatus === 'Verified') return { text: 'Scanned', cls: 'green' };
  if (p.tagStatus === 'Printed') return { text: 'Printed · scan it', cls: 'amber' };
  return { text: 'Not printed', cls: 'muted' };
}

export const STAGE_LABELS: Record<string, string> = {
  Registered: 'At intake',
  SpecialistProcessing: 'Specialist processing',
  SpecialistReturned: 'Back from specialist',
  QualityCheck: 'Quality check',
  PickedUp: 'Bag awaiting intake',
  AtFacility: 'At facility',
};

export const EVENT_LABELS: Record<string, string> = {
  Created: 'Tag created',
  DetailsUpdated: 'Details updated',
  PhotoAdded: 'Photo added',
  ComponentAdded: 'Part added',
  TagPrinted: 'Tag printed',
  TagReprinted: 'Tag reprinted',
  TagPrintFailed: 'Print failed',
  TagVerified: 'Tag scanned on garment',
  Released: 'Released into processing',
  Voided: 'Voided',
};
