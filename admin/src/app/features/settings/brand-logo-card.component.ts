import { Component, OnInit, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { HttpClient, HttpEventType } from '@angular/common/http';
import { environment } from '../../../environments/environment';
import { BrandLogoService, BUILT_IN_LOGO } from '../../core/brand-logo.service';
import { SettingsService } from './settings.service';

interface UploadResult { url: string; previewUrl?: string; width?: number; height?: number }

/**
 * Settings → Brand logo. Uploads a new logo and makes it live everywhere:
 * customer app, ops app, website, invoices and this portal.
 */
@Component({
  selector: 'app-brand-logo-card',
  standalone: true,
  imports: [CommonModule],
  template: `
    <div class="logo-card">
      <div class="preview" [class.dark]="dark()">
        <img [src]="logo.src()" alt="Current Pezvo logo" (error)="logo.failed()" />
      </div>
      <div class="side">
        <p class="state">
          <b>{{ logo.custom() ? 'Uploaded logo is live' : 'Using the built-in logo' }}</b>
          <span>Apps and the website pick up a new logo within a few minutes. Customers who are offline keep the built-in logo until they reconnect.</span>
        </p>
        <ul class="rules">
          <li>PNG or WebP with a <b>transparent background</b>, under 2 MB.</li>
          <li>Wide wordmark, about 3:1, at least 1200 px wide. Trim empty space around it.</li>
          <li>Check it looks right on both backgrounds using the switch below.</li>
        </ul>
        <div class="actions">
          <label class="btn primary" [class.disabled]="busy()">
            {{ busy() ? 'Uploading… ' + progress() + '%' : 'Upload new logo' }}
            <input type="file" accept="image/png,image/webp" (change)="pick($event)" [disabled]="busy()" hidden />
          </label>
          <button type="button" class="btn ghost" (click)="dark.set(!dark())">{{ dark() ? 'Light background' : 'Dark background' }}</button>
          <button type="button" class="btn ghost danger" *ngIf="logo.custom()" (click)="reset()" [disabled]="busy()">Use built-in logo</button>
        </div>
        <p class="msg ok" *ngIf="done()">{{ done() }}</p>
        <p class="msg err" *ngIf="error()">{{ error() }}</p>
      </div>
    </div>
  `,
  styles: [`
    .logo-card { display: flex; gap: 20px; flex-wrap: wrap; align-items: flex-start; background: var(--soft); border: 1px solid var(--line); border-radius: 12px; padding: 16px; margin: 10px 0 4px; }
    .preview { width: 320px; max-width: 100%; height: 140px; border-radius: 10px; border: 1px solid var(--line); background: #fff; display: flex; align-items: center; justify-content: center; padding: 16px; }
    .preview.dark { background: #0b2f36; }
    .preview img { max-width: 100%; max-height: 100%; object-fit: contain; }
    .side { flex: 1; min-width: 260px; display: flex; flex-direction: column; gap: 10px; }
    .state { display: flex; flex-direction: column; gap: 3px; margin: 0; font-size: 13.5px; color: var(--muted); }
    .state b { font-size: 14.5px; color: var(--ink); }
    .rules { margin: 0; padding-left: 18px; font-size: 13px; color: var(--muted); }
    .actions { display: flex; gap: 8px; flex-wrap: wrap; }
    .btn.disabled { opacity: .6; pointer-events: none; }
    .btn.danger { color: #b42318; }
    .msg { margin: 0; font-size: 13px; }
    .msg.ok { color: #067647; }
    .msg.err { color: #b42318; }
  `],
})
export class BrandLogoCardComponent implements OnInit {
  readonly busy = signal(false);
  readonly progress = signal(0);
  readonly dark = signal(false);
  readonly done = signal('');
  readonly error = signal('');

  constructor(public logo: BrandLogoService, private http: HttpClient, private settings: SettingsService) {}

  ngOnInit(): void {
    this.logo.load(true);
  }

  pick(ev: Event): void {
    const input = ev.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = '';
    if (!file) return;
    this.done.set('');
    this.error.set('');
    if (!['image/png', 'image/webp'].includes(file.type)) {
      this.error.set('Use a PNG or WebP file with a transparent background.');
      return;
    }
    if (file.size > 2 * 1024 * 1024) {
      this.error.set('The file is over 2 MB. Export it smaller, about 1200–2000 px wide.');
      return;
    }
    const form = new FormData();
    form.append('file', file, file.name);
    form.append('kind', 'image');
    this.busy.set(true);
    this.progress.set(0);
    this.http
      .post<{ data: UploadResult }>(`${environment.apiBaseUrl}/api/admin/brand/logo/upload`, form, {
        reportProgress: true,
        observe: 'events',
      })
      .subscribe({
        next: (e) => {
          if (e.type === HttpEventType.UploadProgress && e.total) {
            this.progress.set(Math.round((100 * e.loaded) / e.total));
          } else if (e.type === HttpEventType.Response) {
            const url = e.body?.data?.url;
            if (!url) { this.fail('The upload did not return a file address. Try again.'); return; }
            this.save({ brand_logo_blob: url, brand_logo_version: String(Date.now()) }, 'New logo is live.');
          }
        },
        error: (err) => this.fail(err?.error?.message || 'Upload failed. Check the file and try again.'),
      });
  }

  reset(): void {
    if (!confirm('Go back to the logo built into the apps and website?')) return;
    this.busy.set(true);
    this.save({ brand_logo_blob: '', brand_logo_version: String(Date.now()) }, 'Built-in logo restored.');
  }

  private save(values: Record<string, string>, message: string): void {
    this.settings.save(values).subscribe({
      next: () => {
        this.busy.set(false);
        this.done.set(message);
        this.logo.load(true);
      },
      error: () => this.fail('Could not save the logo setting. Try again.'),
    });
  }

  private fail(message: string): void {
    this.busy.set(false);
    this.error.set(message);
  }
}

export { BUILT_IN_LOGO };
