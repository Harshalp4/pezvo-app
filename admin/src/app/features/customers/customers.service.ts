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
  /** Legacy coins (0 after the coin conversion). */
  coinBalance: number;
  /** Pezvo Cash balance in ₹. */
  walletBalance?: number;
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
  /** Staff test account: every order it places is a test order. */
  isTestCustomer?: boolean;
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

/** One automatic pre-check on a referral (shown as a warning chip). */
export interface ReferralCheckFlag {
  code: 'phone_missing' | 'phone_invalid' | 'same_as_referrer' | 'phone_used_elsewhere' | 'same_device' | string;
  label: string;
}

/** A referral in "Referrals to check" (GET /api/admin/referrals). */
export interface ReferralCheck {
  id: string;
  status: 'Pending' | 'AwaitingCheck' | 'Completed' | 'Rejected' | 'Expired';
  friendUserId: string;
  friendName: string | null;
  /** Full number for staff who can manage customers, masked otherwise. */
  friendPhone: string | null;
  referrerUserId: string;
  referrerName: string | null;
  firstOrderNumber: string | null;
  firstOrderDeliveredAt: string | null;
  createdAt: string;
  awaitingCheckSince: string | null;
  checkedAt: string | null;
  rejectionReason: string | null;
  /** Legacy coin referrals: coins paid per side. */
  coinsEarned: number;
  flags: ReferralCheckFlag[];
  /** ₹ held for / credited to the person who shared the code. */
  rewardRupees?: number;
  /** ₹ for the friend (usually 0). */
  friendRewardRupees?: number;
  /** The qualifying order's bill after discounts, before Pezvo Cash. */
  orderAmount?: number | null;
  orderStatus?: string | null;
  creditedAt?: string | null;
}

export interface WalletTxn {
  id: string;
  amount: number;
  type: string;
  description: string;
  orderId: string | null;
  orderNumber: string | null;
  createdAt: string;
}

export interface CustomerWallet {
  balance: number;
  transactions: WalletTxn[];
  welcomeRemaining: number;
  welcomeExpiresAt: string | null;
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

export interface CustomerAttribution {
  channelId: string | null;
  channelName: string | null;
  channelType: string | null;
  method: string;
  methodLabel: string;
  heardFrom: string | null;
  heardFromDetail: string | null;
  heardFromChannelName: string | null;
  installSource: string | null;
  installCampaign: string | null;
  installMedium: string | null;
  installMatch: string | null;
  installAt: string | null;
  firstPromoCode: string | null;
  firstPromoSource: string | null;
}

@Injectable({ providedIn: 'root' })
export class CustomersService {
  private readonly base = `${environment.apiBaseUrl}/api/admin/customers`;

  /** Test customer on / off (needs orders.mark_test). Marking also flags their open orders as test. */
  setTestCustomer(id: string, isTestCustomer: boolean): Observable<{ customerId: string; isTestCustomer: boolean; openOrdersMarked: number }> {
    return this.http
      .put<ApiEnvelope<{ customerId: string; isTestCustomer: boolean; openOrdersMarked: number }>>(
        `${environment.apiBaseUrl}/api/order-controls/customers/${id}/test`, { isTestCustomer })
      .pipe(map((r) => r.data));
  }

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

  /** Marketing attribution ("Came from"). */
  attribution(id: string): Observable<CustomerAttribution> {
    return this.http
      .get<ApiEnvelope<CustomerAttribution>>(`${this.base}/${id}/attribution`)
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

  /** status: AwaitingCheck (queue, oldest first), Completed, Rejected, Pending or all. */
  referralChecks(status: string): Observable<ReferralCheck[]> {
    return this.http
      .get<ApiEnvelope<ReferralCheck[]>>(`${environment.apiBaseUrl}/api/admin/referrals`, {
        params: new HttpParams().set('status', status),
      })
      .pipe(map((r) => r.data));
  }

  referralChecksCount(): Observable<number> {
    return this.http
      .get<ApiEnvelope<{ awaitingCheck: number }>>(`${environment.apiBaseUrl}/api/admin/referrals/count`)
      .pipe(map((r) => r.data.awaitingCheck));
  }

  /** Credits the referral reward (₹ Pezvo Cash) to the person who shared the code. */
  approveReferral(id: string): Observable<boolean> {
    return this.http
      .post<ApiEnvelope<boolean>>(`${environment.apiBaseUrl}/api/admin/referrals/${id}/approve`, {})
      .pipe(map((r) => r.data));
  }

  /** No reward; the referrer (and the friend if they had a reward) gets the reason. */
  rejectReferral(id: string, reason: string): Observable<boolean> {
    return this.http
      .post<ApiEnvelope<boolean>>(`${environment.apiBaseUrl}/api/admin/referrals/${id}/reject`, { reason })
      .pipe(map((r) => r.data));
  }

  /** Pezvo Cash balance and the last 50 movements. */
  wallet(id: string): Observable<CustomerWallet> {
    return this.http
      .get<ApiEnvelope<CustomerWallet>>(`${this.base}/${id}/wallet`)
      .pipe(map((r) => r.data));
  }

  restore(id: string): Observable<CustomerAccountStatus> {
    return this.http
      .patch<ApiEnvelope<CustomerAccountStatus>>(`${this.base}/${id}/restore`, {})
      .pipe(map((r) => r.data));
  }
}
