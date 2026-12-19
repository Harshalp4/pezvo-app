import { Injectable, signal } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { environment } from '../../environments/environment';

/** Built into the portal; shown when no logo is uploaded, or if it fails to load. */
export const BUILT_IN_LOGO = 'assets/logo/pezvo-logo.png';

/**
 * The brand logo every Pezvo surface shows. It is set in Settings → Brand
 * logo; the public config carries `brand_logo_url` (a path on the API).
 */
@Injectable({ providedIn: 'root' })
export class BrandLogoService {
  /** What <img> tags should show right now. */
  readonly src = signal(BUILT_IN_LOGO);
  /** True when an uploaded logo is in use. */
  readonly custom = signal(false);
  private loaded = false;

  constructor(private http: HttpClient) {}

  load(force = false): void {
    if (this.loaded && !force) return;
    this.loaded = true;
    this.http
      .get<{ data: Record<string, string> }>(`${environment.apiBaseUrl}/api/config`)
      .subscribe({
        next: (r) => this.apply(r?.data?.['brand_logo_url']),
        error: () => this.apply(undefined),
      });
  }

  apply(path: string | undefined): void {
    const p = (path || '').trim();
    if (!p) {
      this.src.set(BUILT_IN_LOGO);
      this.custom.set(false);
      return;
    }
    this.src.set(p.startsWith('http') ? p : `${environment.apiBaseUrl}${p}`);
    this.custom.set(true);
  }

  /** An uploaded logo that fails to load falls back to the built-in one. */
  failed(): void {
    this.src.set(BUILT_IN_LOGO);
  }
}
