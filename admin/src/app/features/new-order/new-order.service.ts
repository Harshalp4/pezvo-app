import { Injectable } from '@angular/core';
import { HttpClient, HttpParams } from '@angular/common/http';
import { Observable, map, of, catchError } from 'rxjs';
import { environment } from '../../../environments/environment';

export interface CustomerMatch {
  id: string;
  name: string | null;
  phone: string;
  orderCount: number;
  lastOrderAt: string | null;
}

export interface CareLevelOption {
  id: string;
  code: string;
  name: string;
  benefits: string | null;
  turnaroundHours: number | null;
  isDefault: boolean;
  badgeText: string | null;
  pricePerPiece: number;
  fromPrice: number | null;
}

export interface ServiceOption {
  id: string;
  name: string;
  emoji: string | null;
  category: string;
  displayName?: string | null;
  careLevelsEnabled?: boolean;
  careLevels?: CareLevelOption[];
}

export interface SlotOption {
  id: string;
  date: string | null;
  startTime: string;
  endTime: string;
  available: number;
}

export interface NewOrderPayload {
  leadId?: string | null;
  customerName: string;
  customerPhone: string;
  serviceId: string | null;
  riderCountsAtPickup: boolean;
  items: { serviceId: string; quantity: number; careLevel?: string | null }[] | null;
  pickupSlotId: string | null;
  pickupDate: string | null;
  isUrgent: boolean;
  addressId: string | null;
  address: {
    addressLine1: string;
    addressLine2: string | null;
    city: string;
    pincode: string;
  } | null;
  specialInstructions: string | null;
  /** Care level code ("regular" | "premium" | "express") when the service sells levels. */
  careLevel?: string | null;
}

@Injectable({ providedIn: 'root' })
export class NewOrderService {
  private readonly api = environment.apiBaseUrl;

  constructor(private http: HttpClient) {}

  /** Find an existing customer by phone (returns the closest match, or null). */
  searchCustomer(phone: string): Observable<CustomerMatch | null> {
    const digits = phone.replace(/\D/g, '');
    if (digits.length < 6) return of(null);
    const params = new HttpParams().set('search', digits).set('page', '1').set('pageSize', '5');
    return this.http
      .get<{ data: { items: CustomerMatch[] } }>(`${this.api}/api/admin/customers`, { params })
      .pipe(
        map((r) => {
          const items = r.data?.items ?? [];
          const exact = items.find((c) => (c.phone || '').replace(/\D/g, '').endsWith(digits));
          return exact ?? items[0] ?? null;
        }),
        catchError(() => of(null))
      );
  }

  getServices(): Observable<ServiceOption[]> {
    return this.http
      .get<{ data: ServiceOption[] }>(`${this.api}/api/services`)
      .pipe(map((r) => r.data ?? []), catchError(() => of([])));
  }

  getSlots(date: string): Observable<SlotOption[]> {
    const params = new HttpParams().set('date', date);
    return this.http
      .get<{ data: SlotOption[] }>(`${this.api}/api/slots`, { params })
      .pipe(map((r) => r.data ?? []), catchError(() => of([])));
  }

  create(payload: NewOrderPayload): Observable<{ id: string; orderNumber: string }> {
    return this.http
      .post<{ data: { id: string; orderNumber: string } }>(`${this.api}/api/admin/orders`, payload)
      .pipe(map((r) => r.data));
  }
}
