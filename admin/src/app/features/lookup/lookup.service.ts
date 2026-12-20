import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, map } from 'rxjs';
import { environment } from '../../../environments/environment';

/** found | not_found | invalid | unsupported | not_yours */
export type LookupOutcome = 'found' | 'not_found' | 'invalid' | 'unsupported' | 'not_yours';

export interface LookupMatch {
  kind: 'piece' | 'order';
  code: string;
  pieceId: string | null;
}

export interface LookupOrder {
  id: string;
  orderNumber: string;
  status: string;
  statusLabel: string;
  facilityStage: string | null;
  createdAt: string;
  pickupDate: string | null;
  slotStart: string | null;
  slotEnd: string | null;
  isUrgent: boolean;
  pickedUpAt: string | null;
  facilityReceivedAt: string | null;
  readyAt: string | null;
  outForDeliveryAt: string | null;
  deliveredAt: string | null;
  returnMethod: string | null;
  source: string;
  careKind: 'regular' | 'premium' | 'express';
  careLevelName: string | null;
  area: string | null;
  isExpressDelivery: boolean;
  totalAmount: number;
  paymentStatus: string;
  paymentMethod: string | null;
  paidAt: string | null;
  specialInstructions: string | null;
  facilityNotes: string | null;
  customerName: string;
  customerPhone: string | null;
  address: string | null;
  pincode: string | null;
  pickupRiderName: string | null;
  deliveryRiderName: string | null;
  storeName: string | null;
  garmentTrackingEnabled: boolean;
  itemCount: number;
}

export interface LookupLine {
  id: string;
  label: string;
  serviceName: string;
  garmentTypeName: string | null;
  careLevel: string | null;
  treatmentName: string | null;
  quantity: number;
  taggedCount: number;
  pricePerPiece: number;
  subtotal: number;
}

export interface LookupPiece {
  id: string;
  pieceCode: string;
  label: string;
  serviceName: string;
  garmentTypeName: string | null;
  description: string | null;
  componentLabel: string | null;
  colour: string | null;
  careNotes: string | null;
  conditionNotes: string | null;
  careLevel: string | null;
  stage: string;
  location: string | null;
  tagStatus: string;
  isVoided: boolean;
  voidReason: string | null;
  isOnHold: boolean;
  holdReason: string | null;
  orderItemId: string | null;
  lineLabel: string | null;
  parentPieceId: string | null;
  parentPieceCode: string | null;
  photoUrls: string[];
  scannedInAt: string | null;
  scannedInByName: string | null;
  packedAt: string | null;
  packedByName: string | null;
  handedOverAt: string | null;
  handedOverByName: string | null;
  isMatch: boolean;
}

export interface LookupShoeItem {
  key: string;
  label: string;
  photoUrls: string[];
}

export interface LookupEvent {
  at: string;
  title: string;
  detail: string | null;
  actorName: string | null;
  pieceCode: string | null;
}

export interface LookupResult {
  outcome: LookupOutcome;
  found: boolean;
  message: string;
  matched: LookupMatch | null;
  order: LookupOrder | null;
  lines: LookupLine[];
  pieces: LookupPiece[];
  shoeItems: LookupShoeItem[];
  pickupPhotoUrls: string[];
  timeline: LookupEvent[];
}

interface ApiEnvelope<T> {
  success: boolean;
  message: string | null;
  data: T;
}

@Injectable({ providedIn: 'root' })
export class LookupService {
  private readonly url = `${environment.apiBaseUrl}/api/admin/lookup`;

  constructor(private http: HttpClient) {}

  lookup(code: string): Observable<LookupResult> {
    return this.http.post<ApiEnvelope<LookupResult>>(this.url, { code }).pipe(map((r) => r.data));
  }
}
