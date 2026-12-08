import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, map } from 'rxjs';
import { environment } from '../../../environments/environment';

interface ApiEnvelope<T> {
  success: boolean;
  data: T;
}

export type StaffRole = 'Rider' | 'FacilityStaff' | 'Operator';

export interface StaffMember {
  id: string;
  name: string;
  email: string;
  phone: string;
  role: StaffRole;
  isActive: boolean;
  createdAt: string;
  hasPassword: boolean;
  mustChangePassword: boolean;
  lockedUntil: string | null;
}

export interface CreateStaffRequest {
  name: string;
  email: string | null;
  phone: string;
  role: StaffRole;
  password: string;
}

export interface UpdateStaffRequest {
  name?: string;
  phone?: string;
  isActive?: boolean;
  role?: StaffRole;
}

@Injectable({ providedIn: 'root' })
export class StaffService {
  private readonly base = `${environment.apiBaseUrl}/api/admin/staff`;

  constructor(private http: HttpClient) {}

  list(): Observable<StaffMember[]> {
    return this.http
      .get<ApiEnvelope<StaffMember[]>>(this.base)
      .pipe(map((r) => r.data));
  }

  create(body: CreateStaffRequest): Observable<StaffMember> {
    return this.http
      .post<ApiEnvelope<StaffMember>>(this.base, body)
      .pipe(map((r) => r.data));
  }

  /** Temporary password; the person picks their own at first sign-in. */
  setPassword(id: string, password: string): Observable<StaffMember> {
    return this.http
      .post<ApiEnvelope<StaffMember>>(`${this.base}/${id}/password`, { password })
      .pipe(map((r) => r.data));
  }

  update(id: string, body: UpdateStaffRequest): Observable<StaffMember> {
    return this.http
      .patch<ApiEnvelope<StaffMember>>(`${this.base}/${id}`, body)
      .pipe(map((r) => r.data));
  }
}
