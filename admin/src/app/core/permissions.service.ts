import { Injectable, signal, computed } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, map, tap, of } from 'rxjs';
import { environment } from '../../environments/environment';

interface ApiEnvelope<T> {
  success: boolean;
  message: string | null;
  data: T;
}

interface MyPermissions {
  role: string;
  permissions: string[];
}

/**
 * Holds the signed-in user's RBAC permissions and answers `has(key)`.
 * Loaded once after sign-in; drives nav visibility + route guards.
 * The "Admin" role carries the wildcard "*" and passes every check.
 */
@Injectable({ providedIn: 'root' })
export class PermissionsService {
  private readonly _perms = signal<string[]>([]);
  private readonly _role = signal<string>('');
  readonly loaded = signal(false);

  readonly role = this._role.asReadonly();
  readonly isAdmin = computed(() => this._perms().includes('*'));

  constructor(private http: HttpClient) {}

  /** Fetch the current user's permissions. Safe to call repeatedly. */
  load(): Observable<MyPermissions> {
    return this.http
      .get<ApiEnvelope<MyPermissions>>(
        `${environment.apiBaseUrl}/api/admin/me/permissions`
      )
      .pipe(
        map((r) => r.data),
        tap((d) => {
          this._perms.set(d.permissions || []);
          this._role.set(d.role || '');
          this.loaded.set(true);
        })
      );
  }

  /** Ensure permissions are loaded before continuing (used by guards). */
  ensureLoaded(): Observable<boolean> {
    if (this.loaded()) return of(true);
    return this.load().pipe(map(() => true));
  }

  /** True when the user holds [key]. "a|b" = any of them (routes / nav that two permissions open). */
  has(key: string | undefined | null): boolean {
    if (!key) return true; // no requirement
    const p = this._perms();
    if (p.includes('*')) return true;
    return key.split('|').some((k) => p.includes(k.trim()));
  }

  hasAny(keys: string[]): boolean {
    return keys.some((k) => this.has(k));
  }

  clear(): void {
    this._perms.set([]);
    this._role.set('');
    this.loaded.set(false);
  }
}
