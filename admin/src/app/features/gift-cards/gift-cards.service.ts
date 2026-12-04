import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, map } from 'rxjs';
import { environment } from '../../../environments/environment';

interface ApiEnvelope<T> {
  data: T;
}

export interface GiftCard {
  id: string;
  code: string;
  amount: number;
  isActive: boolean;
  expiresAt: string | null;
  note: string | null;
  createdAt: string;
  redeemedByUserId: string | null;
  redeemedAt: string | null;
  redeemedByName: string | null;
  redeemedByEmail: string | null;
}

export interface CreateGiftCardsRequest {
  amount: number;
  count: number;
  expiresAt: string | null;
  note: string | null;
}

@Injectable({ providedIn: 'root' })
export class GiftCardsService {
  private readonly base = `${environment.apiBaseUrl}/api/admin/gift-cards`;

  constructor(private http: HttpClient) {}

  list(): Observable<GiftCard[]> {
    return this.http.get<ApiEnvelope<GiftCard[]>>(this.base).pipe(map((r) => r.data));
  }

  generate(body: CreateGiftCardsRequest): Observable<GiftCard[]> {
    return this.http.post<ApiEnvelope<GiftCard[]>>(this.base, body).pipe(map((r) => r.data));
  }

  setActive(id: string, isActive: boolean): Observable<GiftCard> {
    return this.http
      .patch<ApiEnvelope<GiftCard>>(`${this.base}/${id}`, { isActive })
      .pipe(map((r) => r.data));
  }
}
