import { Injectable } from '@angular/core';
import { HttpClient, HttpParams } from '@angular/common/http';
import { Observable, map } from 'rxjs';
import { environment } from '../../../environments/environment';

interface ApiEnvelope<T> {
  data: T;
}

export interface LinkedPromo { id: string; code: string; }

export interface MarketingChannel {
  id: string;
  slug: string;
  name: string;
  type: string;
  salespersonName: string | null;
  note: string | null;
  isActive: boolean;
  createdAt: string;
  trackedLink: string;
  promoCodes: LinkedPromo[];
  clicksLast30Days: number;
}

export interface SaveChannelRequest {
  name: string;
  type: string;
  slug?: string | null;
  salespersonName?: string | null;
  note?: string | null;
  promoCodeId?: string | null;
  isActive: boolean;
}

export interface MarketingSpend { id: string; channelId: string; month: string; amount: number; note: string | null; }

export interface MarketingMeta { types: string[]; heardFromOptions: string[]; linkBase: string; }

export interface SourceRow {
  key: string;
  label: string;
  channelId: string | null;
  type: string;
  isActive: boolean;
  clicks: number;
  androidInstalls: number;
  signups: number;
  firstOrders: number;
  repeatCustomers: number;
  revenue: number;
  discount: number;
  spend: number;
  costPerCustomer: number | null;
  revenuePerCustomer: number | null;
  repeatRate: number | null;
}

export interface SourcesReport {
  from: string;
  to: string;
  hasChannels: boolean;
  rows: SourceRow[];
  byType: SourceRow[];
  totals: SourceRow;
  weekly: { weeks: string[]; series: { type: string; counts: number[] }[] };
  salespeople: { channelId: string; name: string; salespersonName: string | null; isActive: boolean; clicks: number; signups: number; firstOrders: number; repeatCustomers: number; revenue: number }[];
  heardFrom: { answer: string; count: number; alsoTracked: number }[];
  methods: { method: string; label: string; count: number }[];
  referrals: ReferralInsights;
}

/** Refer & Earn: referrals created in the range; friends' orders up to today. */
export interface ReferralInsights {
  signups: number;
  firstOrders: number;
  repeatCustomers: number;
  revenue: number;
  /** Legacy coin referrals. */
  coinsToReferrers: number;
  coinsToFriends: number;
  rewarded: number;
  awaitingCheck: number;
  rejected: number;
  topReferrers: TopReferrer[];
  /** Pezvo Cash credited to referrers / friends, and still on hold. */
  rupeesToReferrers?: number;
  rupeesToFriends?: number;
  rupeesOnHold?: number;
  pending?: number;
}

export interface TopReferrer {
  customerId: string;
  name: string | null;
  phone: string | null;
  referralCode: string | null;
  signups: number;
  firstOrders: number;
  revenue: number;
  coinsEarned: number;
  rupeesEarned?: number;
}

@Injectable({ providedIn: 'root' })
export class MarketingService {
  private readonly base = `${environment.apiBaseUrl}/api/admin/marketing`;

  constructor(private http: HttpClient) {}

  meta(): Observable<MarketingMeta> {
    return this.http.get<ApiEnvelope<MarketingMeta>>(`${this.base}/meta`).pipe(map((r) => r.data));
  }

  channels(): Observable<MarketingChannel[]> {
    return this.http.get<ApiEnvelope<MarketingChannel[]>>(`${this.base}/channels`).pipe(map((r) => r.data));
  }

  create(body: SaveChannelRequest): Observable<MarketingChannel> {
    return this.http.post<ApiEnvelope<MarketingChannel>>(`${this.base}/channels`, body).pipe(map((r) => r.data));
  }

  update(id: string, body: SaveChannelRequest): Observable<MarketingChannel> {
    return this.http.put<ApiEnvelope<MarketingChannel>>(`${this.base}/channels/${id}`, body).pipe(map((r) => r.data));
  }

  setActive(id: string, active: boolean): Observable<MarketingChannel> {
    return this.http
      .patch<ApiEnvelope<MarketingChannel>>(`${this.base}/channels/${id}/${active ? 'activate' : 'deactivate'}`, {})
      .pipe(map((r) => r.data));
  }

  spend(id: string): Observable<MarketingSpend[]> {
    return this.http.get<ApiEnvelope<MarketingSpend[]>>(`${this.base}/channels/${id}/spend`).pipe(map((r) => r.data));
  }

  saveSpend(id: string, month: string, amount: number, note: string | null): Observable<unknown> {
    return this.http.put(`${this.base}/channels/${id}/spend`, { month, amount, note });
  }

  sources(from: string, to: string): Observable<SourcesReport> {
    const params = new HttpParams().set('from', from).set('to', to);
    return this.http.get<ApiEnvelope<SourcesReport>>(`${this.base}/sources`, { params }).pipe(map((r) => r.data));
  }
}

/** Spreadsheet-safe CSV cell. */
export function csvCell(v: unknown): string {
  let s = v === null || v === undefined ? '' : String(v);
  if (/^[=+\-@]/.test(s)) s = "'" + s;
  return '"' + s.replace(/"/g, '""') + '"';
}

export function downloadBlob(blob: Blob, filename: string): void {
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}
