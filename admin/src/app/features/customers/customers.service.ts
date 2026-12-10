import { Injectable } from '@angular/core';
import { HttpClient, HttpParams } from '@angular/common/http';
import { Observable, map } from 'rxjs';
import { environment } from '../../../environments/environment';

export interface CustomerListItem {
  id: string;
  name: string | null;
  phone: string;
  email: string | null;
  isStudentVerified: boolean;
  coinBalance: number;
  orderCount: number;
  totalSpent: number;
  lastOrderAt: string | null;
  createdAt: string;
  isActive: boolean;
  isDeleted: boolean;
}

export interface PagedCustomers {
  items: CustomerListItem[];
  totalCount: number;
  page: number;
  pageSize: number;
  totalPages: number;
  hasNext: boolean;
  hasPrevious: boolean;
}

export interface CustomerRecentOrder {
  id: string;
  orderNumber: string;
  status: string;
  totalAmount: number;
  itemCount: number;
  createdAt: string;
}

export interface CustomerDetail {
  id: string;
  name: string | null;
  phone: string;
  email: string | null;
  isStudentVerified: boolean;
  coinBalance: number;
  orderCount: number;
  totalSpent: number;
  averageOrderValue: number;
  firstOrderAt: string | null;
  lastOrderAt: string | null;
  createdAt: string;
  isActive: boolean;
  isDeleted: boolean;
  recentOrders: CustomerRecentOrder[];
  /** Pezvo Wallet balance in ₹ (absent on older API builds). */
  walletBalance?: number;
}

export interface WalletAdjustmentResult {
  userId: string;
  amount: number;
  walletBalance: number;
}

export interface CustomerAccountStatus {
  id: string;
  isActive: boolean;
  isDeleted: boolean;
}

/** One college-ID request (GET /api/admin/student-verifications). */
export interface StudentVerification {
  id: string;
  userId: string;
  customerName: string | null;
  phone: string | null;
  email: string | null;
  /** Signed link, valid about an hour. */
  photoUrl: string;
  status: 'Pending' | 'Approved' | 'Rejected';
  reviewNote: string | null;
  createdAt: string;
  updatedAt: string;
  isStudentVerified: boolean;
}

export interface CustomerListQuery {
  page?: number;
  pageSize?: number;
  search?: string;
}

interface ApiEnvelope<T> {
  success: boolean;
  message: string | null;
  data: T;
}

@Injectable({ providedIn: 'root' })
export class CustomersService {
  private readonly base = `${environment.apiBaseUrl}/api/admin/customers`;

  constructor(private http: HttpClient) {}

  list(query: CustomerListQuery): Observable<PagedCustomers> {
    let params = new HttpParams();
    if (query.page) params = params.set('page', query.page);
    if (query.pageSize) params = params.set('pageSize', query.pageSize);
    if (query.search) params = params.set('search', query.search);
    return this.http
      .get<ApiEnvelope<PagedCustomers>>(this.base, { params })
      .pipe(map((r) => r.data));
  }

  detail(id: string): Observable<CustomerDetail> {
    return this.http
      .get<ApiEnvelope<CustomerDetail>>(`${this.base}/${id}`)
      .pipe(map((r) => r.data));
  }

  disable(id: string): Observable<CustomerAccountStatus> {
    return this.http
      .patch<ApiEnvelope<CustomerAccountStatus>>(`${this.base}/${id}/disable`, {})
      .pipe(map((r) => r.data));
  }

  enable(id: string): Observable<CustomerAccountStatus> {
    return this.http
      .patch<ApiEnvelope<CustomerAccountStatus>>(`${this.base}/${id}/enable`, {})
      .pipe(map((r) => r.data));
  }

  softDelete(id: string): Observable<CustomerAccountStatus> {
    return this.http
      .delete<ApiEnvelope<CustomerAccountStatus>>(`${this.base}/${id}`)
      .pipe(map((r) => r.data));
  }

  /** Credit (amount > 0) or debit (amount < 0) the customer's Pezvo Wallet. Never below ₹0. */
  adjustWallet(id: string, amount: number, reason: string): Observable<WalletAdjustmentResult> {
    return this.http
      .post<ApiEnvelope<WalletAdjustmentResult>>(
        `${environment.apiBaseUrl}/api/admin/users/${id}/wallet-adjustment`,
        { amount, reason }
      )
      .pipe(map((r) => r.data));
  }

  /** status: Pending (queue, oldest first), Approved, Rejected or all. */
  studentVerifications(status: string): Observable<StudentVerification[]> {
    return this.http
      .get<ApiEnvelope<StudentVerification[]>>(
        `${environment.apiBaseUrl}/api/admin/student-verifications`,
        { params: new HttpParams().set('status', status) }
      )
      .pipe(map((r) => r.data));
  }

  /** Approve turns the student discount on; rejecting an approved one turns it off. */
  reviewStudent(id: string, approved: boolean, reviewNote: string | null): Observable<boolean> {
    return this.http
      .patch<ApiEnvelope<boolean>>(
        `${environment.apiBaseUrl}/api/admin/student-verifications/${id}`,
        { approved, reviewNote }
      )
      .pipe(map((r) => r.data));
  }

  restore(id: string): Observable<CustomerAccountStatus> {
    return this.http
      .patch<ApiEnvelope<CustomerAccountStatus>>(`${this.base}/${id}/restore`, {})
      .pipe(map((r) => r.data));
  }
}
