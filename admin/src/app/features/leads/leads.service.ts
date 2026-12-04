import { Injectable } from '@angular/core';
import { HttpClient, HttpParams } from '@angular/common/http';
import { Observable, map } from 'rxjs';
import { environment } from '../../../environments/environment';

/** Mirrors Pezvo.API/Application/DTOs/Lead/LeadDtos.cs */
export interface Lead {
  id: string;
  name: string;
  phone: string;
  pincode: string | null;
  area: string | null;
  service: string | null;
  preferredSlot: string | null;
  notes: string | null;
  source: string | null;
  utm: string | null;
  status: string;
  createdAt: string;
}

export const LEAD_STATUSES = ['New', 'Contacted', 'Converted', 'Rejected'] as const;
export type LeadStatus = (typeof LEAD_STATUSES)[number];

export interface LeadPage {
  items: Lead[];
  total: number;
  page: number;
  pageSize: number;
}

@Injectable({ providedIn: 'root' })
export class LeadsService {
  private base = `${environment.apiBaseUrl}/api/admin/leads`;

  constructor(private http: HttpClient) {}

  /** Server-paginated callback enquiries (search + status filtered server-side). */
  list(
    opts: { status?: string; search?: string; page?: number; pageSize?: number } = {}
  ): Observable<LeadPage> {
    let params = new HttpParams()
      .set('page', String(opts.page ?? 1))
      .set('pageSize', String(opts.pageSize ?? 20));
    if (opts.status) params = params.set('status', opts.status);
    if (opts.search?.trim()) params = params.set('search', opts.search.trim());

    return this.http
      .get<{ data: { leads: Lead[]; total: number; page: number; pageSize: number } }>(
        this.base,
        { params }
      )
      .pipe(
        map((r) => ({
          items: r.data?.leads ?? [],
          total: r.data?.total ?? 0,
          page: r.data?.page ?? 1,
          pageSize: r.data?.pageSize ?? 20,
        }))
      );
  }

  updateStatus(id: string, status: LeadStatus): Observable<void> {
    const params = new HttpParams().set('status', status);
    return this.http
      .put<{ success: boolean }>(`${this.base}/${id}/status`, null, { params })
      .pipe(map(() => void 0));
  }

  delete(id: string): Observable<void> {
    return this.http
      .delete<{ success: boolean }>(`${this.base}/${id}`)
      .pipe(map(() => void 0));
  }
}
