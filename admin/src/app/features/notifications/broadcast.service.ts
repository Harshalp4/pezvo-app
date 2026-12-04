import { Injectable } from '@angular/core';
import { HttpClient, HttpParams } from '@angular/common/http';
import { Observable, map } from 'rxjs';
import { environment } from '../../../environments/environment';

interface ApiEnvelope<T> {
  data: T;
}

export interface BroadcastHistory {
  title: string;
  body: string;
  sentAt: string;
  recipientCount: number;
  readCount: number;
}

@Injectable({ providedIn: 'root' })
export class BroadcastService {
  private readonly base = `${environment.apiBaseUrl}/api/admin/notifications`;

  constructor(private http: HttpClient) {}

  broadcast(title: string, body: string): Observable<number> {
    return this.http
      .post<ApiEnvelope<{ recipients: number }>>(`${this.base}/broadcast`, {
        title,
        body,
      })
      .pipe(map((r) => r.data.recipients));
  }

  getHistory(): Observable<BroadcastHistory[]> {
    return this.http
      .get<ApiEnvelope<BroadcastHistory[]>>(`${this.base}/history`)
      .pipe(map((r) => r.data ?? []));
  }

  deleteBroadcast(sentAt: string, title: string): Observable<void> {
    const params = new HttpParams().set('sentAt', sentAt).set('title', title);
    return this.http.delete<void>(`${this.base}/history`, { params });
  }
}
