import { Injectable } from '@angular/core';
import { HttpClient, HttpParams } from '@angular/common/http';
import { Observable, map } from 'rxjs';
import { environment } from '../../../environments/environment';

interface ApiEnvelope<T> {
  data: T;
}

export interface PromoCode {
  id: string;
  code: string;
  title: string;
  type: string; // 'PercentDiscount' | 'FlatDiscount'
  value: number;
  minOrderAmount: number;
  maxDiscountAmount: number | null;
  maxTotalRedemptions: number | null;
  maxPerUser: number;
  timesRedeemed: number;
  isActive: boolean;
  isHidden: boolean;
  newCustomersOnly: boolean;
  sourceType: string | null;
  sourceName: string | null;
  startsAt: string | null;
  expiresAt: string;
  createdAt: string;
  marketingChannelId?: string | null;
}

export interface MarketingChannelLite {
  id: string;
  name: string;
  type: string;
  isActive: boolean;
}

export interface CreatePromoCodeRequest {
  isActive: boolean;
  code: string;
  title: string;
  type: string;
  value: number;
  minOrderAmount: number;
  maxDiscountAmount: number | null;
  maxTotalRedemptions: number | null;
  maxPerUser: number;
  startsAt: string | null;
  expiresAt: string;
  isHidden: boolean;
  newCustomersOnly: boolean;
  sourceType: string | null;
  sourceName: string | null;
  marketingChannelId: string | null;
}

export type UpdatePromoCodeRequest = Omit<CreatePromoCodeRequest, 'code' | 'isActive'>;

export interface IssuePersonalCouponRequest {
  userIds: string[];
  code: string | null;
  type: string;
  value: number;
  minOrderAmount: number;
  expiresAt: string;
}

export interface IssuePersonalCouponResult {
  code: string;
  issued: number;
  skipped: number;
}

export interface UserSearchResult {
  id: string;
  name: string | null;
  phone: string;
  email: string | null;
}

export interface PromoCodeReport {
  id: string;
  code: string;
  title: string;
  sourceType: string | null;
  sourceName: string | null;
  isHidden: boolean;
  newCustomersOnly: boolean;
  isActive: boolean;
  expiresAt: string;
  signups: number;
  redemptions: number;
  orders: number;
  revenue: number;
  discountGiven: number;
  maxTotalRedemptions: number | null;
}

@Injectable({ providedIn: 'root' })
export class CouponsService {
  private readonly base = `${environment.apiBaseUrl}/api/admin/coupons`;

  constructor(private http: HttpClient) {}

  list(): Observable<PromoCode[]> {
    return this.http
      .get<ApiEnvelope<PromoCode[]>>(this.base)
      .pipe(map((r) => r.data));
  }

  create(body: CreatePromoCodeRequest): Observable<PromoCode> {
    return this.http
      .post<ApiEnvelope<PromoCode>>(this.base, body)
      .pipe(map((r) => r.data));
  }

  update(id: string, body: UpdatePromoCodeRequest): Observable<PromoCode> {
    return this.http
      .put<ApiEnvelope<PromoCode>>(`${this.base}/${id}`, body)
      .pipe(map((r) => r.data));
  }

  setActive(id: string, active: boolean): Observable<PromoCode> {
    const action = active ? 'activate' : 'deactivate';
    return this.http
      .patch<ApiEnvelope<PromoCode>>(`${this.base}/${id}/${action}`, {})
      .pipe(map((r) => r.data));
  }

  report(): Observable<PromoCodeReport[]> {
    return this.http
      .get<ApiEnvelope<PromoCodeReport[]>>(`${this.base}/report`)
      .pipe(map((r) => r.data));
  }

  issuePersonal(
    body: IssuePersonalCouponRequest
  ): Observable<IssuePersonalCouponResult> {
    return this.http
      .post<ApiEnvelope<IssuePersonalCouponResult>>(`${this.base}/personal`, body)
      .pipe(map((r) => r.data));
  }

  channels(): Observable<MarketingChannelLite[]> {
    return this.http
      .get<ApiEnvelope<MarketingChannelLite[]>>(`${environment.apiBaseUrl}/api/admin/marketing/channels`)
      .pipe(map((r) => r.data));
  }

  searchUsers(q: string): Observable<UserSearchResult[]> {
    const params = new HttpParams().set('search', q).set('pageSize', 10);
    return this.http
      .get<ApiEnvelope<{ items: UserSearchResult[] }>>(
        `${environment.apiBaseUrl}/api/admin/customers`,
        { params }
      )
      .pipe(map((r) => r.data.items));
  }
}
