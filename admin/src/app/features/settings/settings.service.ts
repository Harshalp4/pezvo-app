import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, map } from 'rxjs';
import { environment } from '../../../environments/environment';

interface ApiEnvelope<T> {
  data: T;
}

export type ConfigMap = Record<string, string>;

@Injectable({ providedIn: 'root' })
export class SettingsService {
  private readonly base = `${environment.apiBaseUrl}/api/admin/config`;

  constructor(private http: HttpClient) {}

  get(): Observable<ConfigMap> {
    return this.http
      .get<ApiEnvelope<ConfigMap>>(this.base)
      .pipe(map((r) => r.data));
  }

  save(updates: ConfigMap): Observable<ConfigMap> {
    return this.http
      .patch<ApiEnvelope<ConfigMap>>(this.base, updates)
      .pipe(map((r) => r.data));
  }
}
