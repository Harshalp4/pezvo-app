import { Injectable } from '@angular/core';
import { HttpClient, HttpParams } from '@angular/common/http';
import { Observable, map } from 'rxjs';
import { environment } from '../../../environments/environment';

interface ApiEnvelope<T> {
  success: boolean;
  data: T;
  message?: string;
}

/** Where a review came from. Must match the API's allowed list. */
export const REVIEW_SOURCES = ['Google', 'WhatsApp', 'In person', 'App', 'Other'] as const;

/** Areas we serve, offered as suggestions (free text is allowed). */
export const REVIEW_AREAS = ['Palava', 'Runwal Gardens', 'Lodha', 'Dombivli East'];

export interface Review {
  id: string;
  author: string;
  area: string | null;
  service: string | null;
  quote: string;
  rating: number;
  source: string | null;
  sourceUrl: string | null;
  isPublished: boolean;
  sortOrder: number;
  createdAt: string;
}

export interface SaveReviewRequest {
  author: string;
  area: string | null;
  service: string | null;
  quote: string;
  rating: number;
  source: string | null;
  sourceUrl: string | null;
  isPublished: boolean;
  /** 0 = add at the end (create) or keep the current place (edit). */
  sortOrder: number;
}

/** Admin → Marketing → Customer reviews (real testimonials shown on pezvo.in). */
@Injectable({ providedIn: 'root' })
export class ReviewsService {
  private readonly base = `${environment.apiBaseUrl}/api/admin/testimonials`;

  constructor(private http: HttpClient) {}

  list(published?: boolean): Observable<Review[]> {
    let params = new HttpParams();
    if (published !== undefined) params = params.set('published', String(published));
    return this.http.get<ApiEnvelope<Review[]>>(this.base, { params }).pipe(map((r) => r.data ?? []));
  }

  create(body: SaveReviewRequest): Observable<Review> {
    return this.http.post<ApiEnvelope<Review>>(this.base, body).pipe(map((r) => r.data));
  }

  update(id: string, body: SaveReviewRequest): Observable<Review> {
    return this.http.put<ApiEnvelope<Review>>(`${this.base}/${id}`, body).pipe(map((r) => r.data));
  }

  setPublished(id: string, isPublished: boolean): Observable<Review> {
    return this.http
      .patch<ApiEnvelope<Review>>(`${this.base}/${id}/published`, { isPublished })
      .pipe(map((r) => r.data));
  }

  /** Returns the whole list in its new order. */
  move(id: string, direction: 'up' | 'down'): Observable<Review[]> {
    return this.http
      .post<ApiEnvelope<Review[]>>(`${this.base}/${id}/move`, { direction })
      .pipe(map((r) => r.data ?? []));
  }

  delete(id: string): Observable<void> {
    return this.http.delete<ApiEnvelope<unknown>>(`${this.base}/${id}`).pipe(map(() => undefined));
  }

  /** Active service names for the Service suggestions (public list; fails soft in the page). */
  serviceNames(): Observable<string[]> {
    return this.http
      .get<ApiEnvelope<{ name: string; isActive?: boolean }[]>>(`${environment.apiBaseUrl}/api/services`)
      .pipe(map((r) => [...new Set((r.data ?? []).filter((s) => s.isActive !== false).map((s) => s.name))]));
  }
}
