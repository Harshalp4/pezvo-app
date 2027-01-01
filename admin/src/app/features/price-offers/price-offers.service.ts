import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, map } from 'rxjs';
import { environment } from '../../../environments/environment';

interface ApiEnvelope<T> {
  data: T;
}

export interface PriceOffer {
  id: string;
  name: string;
  serviceId: string;
  /** Care level codes; empty = every line of the service. */
  levels: string[];
  /** Items; empty = every item of the service. */
  garmentIds: string[];
  kind: 'percent' | 'flat';
  value: number;
  /** yyyy-MM-dd, inclusive, India time. */
  starts: string;
  ends: string;
  badge: string | null;
  active: boolean;
}

export interface OfferCatalogItem {
  id: string;
  name: string;
  price: number;
  carePrices: Record<string, number> | null;
}

export interface OfferCatalogService {
  id: string;
  name: string;
  levels: { code: string; name: string }[];
  items: OfferCatalogItem[];
}

export interface PriceOffersData {
  offers: PriceOffer[];
  services: OfferCatalogService[];
  today: string;
}

@Injectable({ providedIn: 'root' })
export class PriceOffersService {
  private readonly base = `${environment.apiBaseUrl}/api/admin/promo-offers`;

  constructor(private http: HttpClient) {}

  load(): Observable<PriceOffersData> {
    return this.http.get<ApiEnvelope<PriceOffersData>>(this.base).pipe(map((r) => r.data));
  }

  save(offers: PriceOffer[]): Observable<PriceOffer[]> {
    return this.http
      .put<ApiEnvelope<{ offers: PriceOffer[] }>>(this.base, offers)
      .pipe(map((r) => r.data.offers));
  }
}

/** Same rule as the API: rounded down to the rupee, never below ₹1. */
export function offerPrice(o: Pick<PriceOffer, 'kind' | 'value'>, list: number): number {
  const p = Math.floor(o.kind === 'flat' ? list - o.value : (list * (100 - o.value)) / 100);
  return p < 1 ? Math.min(1, list) : p;
}

export function defaultBadge(o: Pick<PriceOffer, 'kind' | 'value'>): string {
  return o.kind === 'flat' ? `₹${o.value} OFF` : `${o.value}% OFF`;
}
