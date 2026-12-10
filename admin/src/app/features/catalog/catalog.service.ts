import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, map } from 'rxjs';
import { environment } from '../../../environments/environment';

export interface AdminService {
  id: string;
  name: string;
  description: string | null;
  category: string;
  pricePerPiece: number;
  emoji: string | null;
  iconUrl: string | null;
  isActive: boolean;
  sortOrder: number;
  garmentCount: number;
  treatmentCount: number;
  careLevelsEnabled?: boolean;
  displayName?: string | null;
}

export interface CreateServiceRequest {
  name: string;
  description: string | null;
  category: string | null;
  pricePerPiece: number;
  emoji: string | null;
  sortOrder: number | null;
}

export interface UpdateServiceRequest {
  name?: string | null;
  description?: string | null;
  category?: string | null;
  pricePerPiece?: number | null;
  emoji?: string | null;
  isActive?: boolean | null;
  sortOrder?: number | null;
}

export interface AdminGarment {
  id: string;
  serviceId: string;
  serviceName: string;
  name: string;
  emoji: string | null;
  priceOverride: number | null;
  sortOrder: number;
}

export interface CreateGarmentRequest {
  serviceId: string;
  name: string;
  emoji: string | null;
  priceOverride: number | null;
  sortOrder: number | null;
}

export interface UpdateGarmentRequest {
  name?: string | null;
  emoji?: string | null;
  priceOverride?: number | null;
  sortOrder?: number | null;
}

export interface AdminTreatment {
  id: string;
  serviceId: string;
  serviceName: string;
  name: string;
  description: string | null;
  priceMultiplier: number;
  isActive: boolean;
  sortOrder: number;
}

export interface CreateTreatmentRequest {
  serviceId: string;
  name: string;
  description: string | null;
  priceMultiplier: number;
  sortOrder: number | null;
}

export interface UpdateTreatmentRequest {
  name?: string | null;
  description?: string | null;
  priceMultiplier?: number | null;
  isActive?: boolean | null;
  sortOrder?: number | null;
}

// ============ Care levels (Regular / Premium / Premium Express) ============
export type CareLevelCode = 'regular' | 'premium' | 'express';
/** How level badges are drawn for customers: corner ribbon, small label, or hidden. */
export type CareBadgeStyle = 'ribbon' | 'label' | 'none';

/** One tick (included) or cross (not included) on a level card. */
export interface CareLevelFeature {
  label: string;
  included: boolean;
}

export interface AdminCareLevel {
  id: string | null; // null = not saved yet (defaults shown)
  code: CareLevelCode;
  name: string;
  benefits: string | null;
  priceMultiplier: number;
  turnaroundHours: number | null;
  coinMultiplier: number;
  isDefault: boolean;
  badgeText: string | null;
  showBadge: boolean;
  isActive: boolean;
  sortOrder: number;
  features: CareLevelFeature[] | null;
  imageUrl: string | null;
  autoMostChosen: boolean;
}

export interface AdminCareItemPrice {
  code: CareLevelCode;
  computedPrice: number;
  overridePrice: number | null;
  price: number;
}

export interface AdminCareItem {
  garmentTypeId: string;
  name: string;
  basePrice: number;
  prices: AdminCareItemPrice[];
}

export interface AdminCareLevels {
  serviceId: string;
  name: string;
  displayName: string | null;
  careLevelsEnabled: boolean;
  pricePerPiece: number;
  levels: AdminCareLevel[];
  items: AdminCareItem[];
  badgeStyle?: CareBadgeStyle;
}

export interface UpdateCareLevelRequest {
  code: CareLevelCode;
  name: string;
  benefits: string | null;
  priceMultiplier: number;
  turnaroundHours: number | null;
  coinMultiplier: number;
  isDefault: boolean;
  badgeText: string | null;
  showBadge: boolean;
  isActive: boolean;
  features: CareLevelFeature[];
  imageUrl: string | null;
  autoMostChosen: boolean;
}

export interface UpdateCareLevelsRequest {
  careLevelsEnabled: boolean;
  displayName: string | null;
  levels: UpdateCareLevelRequest[];
  badgeStyle: CareBadgeStyle;
}

interface ApiEnvelope<T> {
  success: boolean;
  message: string | null;
  data: T;
}

@Injectable({ providedIn: 'root' })
export class CatalogService {
  private readonly base = `${environment.apiBaseUrl}/api/admin/catalog`;

  constructor(private http: HttpClient) {}

  // Services
  listServices(): Observable<AdminService[]> {
    return this.http
      .get<ApiEnvelope<AdminService[]>>(`${this.base}/services`)
      .pipe(map((r) => r.data));
  }
  createService(body: CreateServiceRequest): Observable<AdminService> {
    return this.http
      .post<ApiEnvelope<AdminService>>(`${this.base}/services`, body)
      .pipe(map((r) => r.data));
  }
  updateService(id: string, body: UpdateServiceRequest): Observable<AdminService> {
    return this.http
      .patch<ApiEnvelope<AdminService>>(`${this.base}/services/${id}`, body)
      .pipe(map((r) => r.data));
  }

  // Garments
  listGarments(serviceId?: string): Observable<AdminGarment[]> {
    const url = serviceId
      ? `${this.base}/garments?serviceId=${serviceId}`
      : `${this.base}/garments`;
    return this.http
      .get<ApiEnvelope<AdminGarment[]>>(url)
      .pipe(map((r) => r.data));
  }
  createGarment(body: CreateGarmentRequest): Observable<AdminGarment> {
    return this.http
      .post<ApiEnvelope<AdminGarment>>(`${this.base}/garments`, body)
      .pipe(map((r) => r.data));
  }
  updateGarment(id: string, body: UpdateGarmentRequest): Observable<AdminGarment> {
    return this.http
      .patch<ApiEnvelope<AdminGarment>>(`${this.base}/garments/${id}`, body)
      .pipe(map((r) => r.data));
  }
  deleteGarment(id: string): Observable<boolean> {
    return this.http
      .delete<ApiEnvelope<boolean>>(`${this.base}/garments/${id}`)
      .pipe(map((r) => r.data));
  }

  // Treatments
  listTreatments(serviceId?: string): Observable<AdminTreatment[]> {
    const url = serviceId
      ? `${this.base}/treatments?serviceId=${serviceId}`
      : `${this.base}/treatments`;
    return this.http
      .get<ApiEnvelope<AdminTreatment[]>>(url)
      .pipe(map((r) => r.data));
  }
  createTreatment(body: CreateTreatmentRequest): Observable<AdminTreatment> {
    return this.http
      .post<ApiEnvelope<AdminTreatment>>(`${this.base}/treatments`, body)
      .pipe(map((r) => r.data));
  }
  updateTreatment(id: string, body: UpdateTreatmentRequest): Observable<AdminTreatment> {
    return this.http
      .patch<ApiEnvelope<AdminTreatment>>(`${this.base}/treatments/${id}`, body)
      .pipe(map((r) => r.data));
  }

  // Care levels
  getCareLevels(serviceId: string): Observable<AdminCareLevels> {
    return this.http
      .get<ApiEnvelope<AdminCareLevels>>(`${this.base}/services/${serviceId}/care-levels`)
      .pipe(map((r) => r.data));
  }
  updateCareLevels(serviceId: string, body: UpdateCareLevelsRequest): Observable<AdminCareLevels> {
    return this.http
      .put<ApiEnvelope<AdminCareLevels>>(`${this.base}/services/${serviceId}/care-levels`, body)
      .pipe(map((r) => r.data));
  }
  /** Upload a level's before/after picture; returns its URL. */
  uploadCareLevelImage(serviceId: string, file: File): Observable<string> {
    const form = new FormData();
    form.append('file', file);
    return this.http
      .post<ApiEnvelope<{ url: string }>>(`${this.base}/services/${serviceId}/care-levels/image`, form)
      .pipe(map((r) => r.data.url));
  }
    /** price null = go back to the computed price (clears the override). */
  setCareItemPrice(
    serviceId: string,
    code: CareLevelCode,
    garmentTypeId: string,
    price: number | null
  ): Observable<AdminCareLevels> {
    return this.http
      .put<ApiEnvelope<AdminCareLevels>>(
        `${this.base}/services/${serviceId}/care-levels/${code}/prices/${garmentTypeId}`,
        { price }
      )
      .pipe(map((r) => r.data));
  }
}
