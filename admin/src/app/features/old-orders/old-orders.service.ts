import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, map, of, catchError } from 'rxjs';
import { environment } from '../../../environments/environment';

interface ApiEnvelope<T> {
  success: boolean;
  message: string | null;
  data: T;
}

/** Public catalogue shape from GET /api/services (subset the form needs). */
export interface CatalogueGarment {
  id: string;
  name: string;
  emoji: string | null;
  priceOverride: number | null;
}

export interface CatalogueService {
  id: string;
  name: string;
  emoji: string | null;
  category: string;
  pricePerPiece: number;
  garmentTypes: CatalogueGarment[];
}

export interface ImportColumns {
  columns: string[];
  statuses: string[];
  paymentStatuses: string[];
  paymentMethods: string[];
  maxOrdersPerBatch: number;
}

export interface ImportOrderItem {
  service: string;
  garment?: string | null;
  quantity: number;
  pricePerPiece?: number | null;
}

export interface ImportOrder {
  orderRef: string;
  customerName: string;
  phone: string;
  /** yyyy-MM-dd (IST calendar date). */
  orderDate: string;
  deliveredDate?: string | null;
  status?: 'Delivered' | 'Cancelled';
  paymentStatus?: 'Paid' | 'Pending' | 'Refunded';
  paymentMethod?: 'Cash' | 'UPI' | 'Online' | null;
  discount?: number | null;
  notes?: string | null;
  address?: string | null;
  pincode?: string | null;
  items: ImportOrderItem[];
}

export interface ParseError {
  row: number;
  message: string;
}

export interface ParseCsvResponse {
  orders: ImportOrder[];
  errors: ParseError[];
  rowCount: number;
}

export type ImportOutcome = 'created' | 'skipped' | 'error' | 'valid';

export interface ImportOrderResult {
  orderRef: string;
  outcome: ImportOutcome;
  message: string | null;
  orderNumber: string | null;
  orderId: string | null;
  total: number | null;
}

export interface ImportOrdersResponse {
  batchId: string;
  dryRun: boolean;
  created: number;
  skipped: number;
  failed: number;
  results: ImportOrderResult[];
}

/**
 * Historical ("old") orders: one-off form entry plus CSV/Excel bulk import.
 * Every call requires the `orders.create` permission.
 */
@Injectable({ providedIn: 'root' })
export class OldOrdersService {
  private readonly api = environment.apiBaseUrl;

  constructor(private http: HttpClient) {}

  getServices(): Observable<CatalogueService[]> {
    return this.http
      .get<ApiEnvelope<CatalogueService[]>>(`${this.api}/api/services`)
      .pipe(
        map((r) =>
          (r.data ?? []).map((s) => ({
            ...s,
            garmentTypes: s.garmentTypes ?? [],
          }))
        ),
        catchError(() => of([]))
      );
  }

  getColumns(): Observable<ImportColumns> {
    return this.http
      .get<ApiEnvelope<ImportColumns>>(`${this.api}/api/admin/orders/import/columns`)
      .pipe(map((r) => r.data));
  }

  /** Raw CSV bytes for the "Download sample" button. */
  downloadSample(): Observable<Blob> {
    return this.http.get(`${this.api}/api/admin/orders/import/sample.csv`, {
      responseType: 'blob',
    });
  }

  parseCsv(csv: string): Observable<ParseCsvResponse> {
    return this.http
      .post<ApiEnvelope<ParseCsvResponse>>(`${this.api}/api/admin/orders/import/parse`, { csv })
      .pipe(map((r) => r.data));
  }

  importOrders(orders: ImportOrder[], dryRun: boolean): Observable<ImportOrdersResponse> {
    return this.http
      .post<ApiEnvelope<ImportOrdersResponse>>(`${this.api}/api/admin/orders/import`, {
        orders,
        dryRun,
      })
      .pipe(map((r) => r.data));
  }

  createHistorical(order: ImportOrder): Observable<ImportOrderResult> {
    return this.http
      .post<ApiEnvelope<ImportOrderResult>>(`${this.api}/api/admin/orders/historical`, order)
      .pipe(map((r) => r.data));
  }
}
