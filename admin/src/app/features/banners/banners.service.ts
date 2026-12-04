import { Injectable } from '@angular/core';
import {
  HttpClient,
  HttpEvent,
  HttpParams,
} from '@angular/common/http';
import { Observable, map } from 'rxjs';
import { environment } from '../../../environments/environment';

interface ApiEnvelope<T> {
  success: boolean;
  data: T;
  message?: string;
}

export type BannerMediaType = 'image' | 'video';
export type BannerActionType = 'route' | 'url' | 'none';
export type BannerSlot = 'top' | 'mid' | 'strip';
export type BannerStatus = 'inactive' | 'scheduled' | 'live' | 'expired';
export type BannerUploadKind = 'image' | 'wide' | 'video';

export interface BannerRouteOption {
  value: string;
  label: string;
}

export interface BannerOptions {
  routes: BannerRouteOption[];
  slots: string[];
  maxImageBytes: number;
  maxVideoBytes: number;
}

export interface SaveBannerRequest {
  title: string;
  subtitle?: string;
  imageUrl?: string;
  wideImageUrl?: string;
  mediaType: BannerMediaType;
  videoUrl?: string;
  emoji?: string;
  gradientStart?: string;
  gradientEnd?: string;
  actionType: BannerActionType;
  actionValue?: string;
  displayOrder: number;
  isActive: boolean;
  startDate?: string; // ISO UTC
  endDate?: string; // ISO UTC
  showOnApp: boolean;
  showOnWebsite: boolean;
  appSlot: BannerSlot;
  promoCodeId?: string | null;
}

export interface BannerAdminDto extends SaveBannerRequest {
  id: string;
  status: BannerStatus;
  views: number;
  clicks: number;
  createdAt: string;
  updatedAt: string;
  auditLog?: string;
}

export interface BannerStatRow {
  date: string;
  surface: 'app' | 'web';
  views: number;
  clicks: number;
}

export interface BannerUploadResult {
  url: string;
  kind: BannerUploadKind;
  contentType: string;
  bytes: number;
  width: number;
  height: number;
}

@Injectable({ providedIn: 'root' })
export class BannersService {
  private readonly base = `${environment.apiBaseUrl}/api/admin/banners`;

  constructor(private http: HttpClient) {}

  options(): Observable<BannerOptions> {
    return this.http
      .get<ApiEnvelope<BannerOptions>>(`${this.base}/options`)
      .pipe(map((r) => r.data));
  }

  list(): Observable<BannerAdminDto[]> {
    return this.http
      .get<ApiEnvelope<BannerAdminDto[]>>(this.base)
      .pipe(map((r) => r.data));
  }

  get(id: string): Observable<BannerAdminDto> {
    return this.http
      .get<ApiEnvelope<BannerAdminDto>>(`${this.base}/${id}`)
      .pipe(map((r) => r.data));
  }

  stats(id: string, days = 30): Observable<BannerStatRow[]> {
    const params = new HttpParams().set('days', days);
    return this.http
      .get<ApiEnvelope<BannerStatRow[]>>(`${this.base}/${id}/stats`, { params })
      .pipe(map((r) => r.data ?? []));
  }

  create(body: SaveBannerRequest): Observable<BannerAdminDto> {
    return this.http
      .post<ApiEnvelope<BannerAdminDto>>(this.base, body)
      .pipe(map((r) => r.data));
  }

  update(id: string, body: SaveBannerRequest): Observable<BannerAdminDto> {
    return this.http
      .put<ApiEnvelope<BannerAdminDto>>(`${this.base}/${id}`, body)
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

  /**
   * Multipart upload. Emits raw HttpEvents so the caller can render progress;
   * the final HttpResponse body is an ApiEnvelope<BannerUploadResult>.
   */
  upload(
    file: File,
    kind: BannerUploadKind
  ): Observable<HttpEvent<ApiEnvelope<BannerUploadResult>>> {
    const form = new FormData();
    form.append('file', file, file.name);
    form.append('kind', kind);
    return this.http.post<ApiEnvelope<BannerUploadResult>>(
      `${this.base}/upload`,
      form,
      { reportProgress: true, observe: 'events' }
    );
  }
}
