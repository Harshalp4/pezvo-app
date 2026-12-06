import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, map } from 'rxjs';
import { environment } from '../../../environments/environment';
import { PromoCode } from '../coupons/coupons.service';

interface ApiEnvelope<T> {
  success: boolean;
  data: T;
  message?: string;
}

export type RibbonActionType = 'apply_code' | 'route' | 'url' | 'none';
export type RibbonStyle = 'gold' | 'teal' | 'cream';
export type RibbonHomeStyle = 'ribbon' | 'ticket';
export type RibbonAudience = 'everyone' | 'new' | 'returning';
export type RibbonStatus = 'live' | 'scheduled' | 'paused' | 'ended';
export type RibbonScreen =
  | 'home'
  | 'services'
  | 'summary'
  | 'orders'
  | 'order_card'
  | 'profile'
  | 'rewards';

export interface RibbonRouteOption {
  value: string;
  label: string;
}

export interface OfferRibbonOptions {
  routes: RibbonRouteOption[];
  screens: string[];
  styles: string[];
  homeStyles: string[];
  actionTypes: string[];
  audiences: string[];
}

export interface SaveOfferRibbonRequest {
  text: string;
  promoCodeId: string | null;
  actionType: RibbonActionType;
  actionValue?: string | null;
  style: RibbonStyle;
  homeStyle: RibbonHomeStyle;
  ticketTitle?: string | null;
  ticketSubtitle?: string | null;
  screens: RibbonScreen[];
  showSideTab: boolean;
  cornerLabel?: string | null;
  /** Service ids, or ["all"]. */
  cornerServiceIds: string[];
  cornerOnBookCard: boolean;
  cornerOnRewardsCard: boolean;
  audience: RibbonAudience;
  startsAt?: string; // ISO UTC
  endsAt?: string; // ISO UTC
  showCountdown: boolean;
  dismissible: boolean;
  displayOrder: number;
  isActive: boolean;
}

export interface OfferRibbonAdminDto extends SaveOfferRibbonRequest {
  id: string;
  promoCode: string | null;
  status: RibbonStatus;
  createdAt: string;
  updatedAt: string | null;
  auditLog?: string | null;
}

/** Subset of GET /api/services the sash picker needs. */
export interface RibbonServiceOption {
  id: string;
  name: string;
  emoji?: string | null;
}

@Injectable({ providedIn: 'root' })
export class OfferRibbonsService {
  private readonly base = `${environment.apiBaseUrl}/api/admin/offer-ribbons`;

  constructor(private http: HttpClient) {}

  options(): Observable<OfferRibbonOptions> {
    return this.http
      .get<ApiEnvelope<OfferRibbonOptions>>(`${this.base}/options`)
      .pipe(map((r) => r.data));
  }

  promos(): Observable<PromoCode[]> {
    return this.http
      .get<ApiEnvelope<PromoCode[]>>(`${this.base}/promos`)
      .pipe(map((r) => r.data ?? []));
  }

  list(): Observable<OfferRibbonAdminDto[]> {
    return this.http
      .get<ApiEnvelope<OfferRibbonAdminDto[]>>(this.base)
      .pipe(map((r) => r.data ?? []));
  }

  get(id: string): Observable<OfferRibbonAdminDto> {
    return this.http
      .get<ApiEnvelope<OfferRibbonAdminDto>>(`${this.base}/${id}`)
      .pipe(map((r) => r.data));
  }

  create(body: SaveOfferRibbonRequest): Observable<OfferRibbonAdminDto> {
    return this.http
      .post<ApiEnvelope<OfferRibbonAdminDto>>(this.base, body)
      .pipe(map((r) => r.data));
  }

  update(id: string, body: SaveOfferRibbonRequest): Observable<OfferRibbonAdminDto> {
    return this.http
      .put<ApiEnvelope<OfferRibbonAdminDto>>(`${this.base}/${id}`, body)
      .pipe(map((r) => r.data));
  }

  pause(id: string): Observable<void> {
    return this.http
      .patch<ApiEnvelope<unknown>>(`${this.base}/${id}/pause`, {})
      .pipe(map(() => void 0));
  }

  resume(id: string): Observable<void> {
    return this.http
      .patch<ApiEnvelope<unknown>>(`${this.base}/${id}/resume`, {})
      .pipe(map(() => void 0));
  }

  delete(id: string): Observable<void> {
    return this.http
      .delete<ApiEnvelope<unknown>>(`${this.base}/${id}`)
      .pipe(map(() => void 0));
  }

  /** Active services from the public catalogue, for the corner-sash picker. */
  services(): Observable<RibbonServiceOption[]> {
    return this.http
      .get<ApiEnvelope<RibbonServiceOption[]>>(`${environment.apiBaseUrl}/api/services`)
      .pipe(map((r) => (r.data ?? []).map((s) => ({ id: s.id, name: s.name, emoji: s.emoji }))));
  }
}
