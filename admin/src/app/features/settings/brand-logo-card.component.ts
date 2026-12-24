import { Component, HostListener, OnDestroy, OnInit, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { HttpClient, HttpEventType } from '@angular/common/http';
import { environment } from '../../../environments/environment';
import { BrandLogoService, BUILT_IN_LOGO } from '../../core/brand-logo.service';
import { SettingsService } from './settings.service';

interface UploadResult { url: string; previewUrl?: string; width?: number; height?: number }

/**
 * Settings → Brand logo. Uploads a new logo for the customer app, ops app
 * and invoices. The website and this portal show the same logo as a built-in copy (ask to update them when the logo changes).
 */
@Component({
  selector: 'app-brand-logo-card',
  standalone: true,
  imports: [CommonModule],
  template: `
    <div class="logo-card">
      <div
        class="drop"
        [class.dark]="dark()"
        [class.over]="dragOver()"
        (dragover)="onDragOver($event)"
        (dragleave)="dragOver.set(false)"
        (drop)="onDrop($event)"
      >
        <img [src]="pending()?.url || logo.src()" [alt]="pending() ? 'New logo, not live yet' : 'Current Pezvo logo'" (error)="logo.failed()" />
        <span class="drop-hint" *ngIf="!pending()">Drop a logo file here, or paste it (Ctrl/⌘+V)</span>
        <span class="drop-hint new" *ngIf="pending()">New logo, not live yet</span>
      </div>
      <div class="side">
        <p class="state">
          <b>{{ logo.custom() ? 'Uploaded logo is live' : 'Using the built-in logo' }}</b>
          <span>The apps pick up a new logo within a few minutes. Customers who are offline keep the built-in logo until they reconnect.</span>
        </p>
        <ul class="rules">
          <li>PNG or WebP with a <b>transparent background</b>, under 2 MB.</li>
          <li>Wide wordmark, about 3:1, at least 1200 px wide. Trim empty space around it.</li>
          <li>Check it looks right on both backgrounds using the switch below.</li>
        </ul>

        <div class="confirm" *ngIf="pending() as p">
          <span><b>{{ p.file.name }}</b> · {{ p.kb }} KB{{ p.size ? ' · ' + p.size : '' }}</span>
          <div class="actions">
            <button type="button" class="btn primary" (click)="confirmUpload()" [disabled]="busy()">
              {{ busy() ? 'Uploading… ' + progress() + '%' : 'Make this the live logo' }}
            </button>
            <button type="button" class="btn ghost" (click)="clearPending()" [disabled]="busy()">Cancel</button>
          </div>
        </div>

        <div class="actions" *ngIf="!pending()">
          <label class="btn primary" [class.disabled]="busy()">
            Choose file
            <input type="file" accept="image/png,image/webp" (change)="pick($event)" [disabled]="busy()" hidden />
          </label>
          <button type="button" class="btn ghost" (click)="pasteFromClipboard()" [disabled]="busy()">Paste from clipboard</button>
          <button type="button" class="btn ghost" (click)="dark.set(!dark())">{{ dark() ? 'Light background' : 'Dark background' }}</button>
          <button type="button" class="btn ghost danger" *ngIf="logo.custom()" (click)="reset()" [disabled]="busy()">Use built-in logo</button>
        </div>
        <button type="button" class="link" *ngIf="pending()" (click)="dark.set(!dark())">{{ dark() ? 'Check on light background' : 'Check on dark background' }}</button>
        <p class="msg ok" *ngIf="done()">{{ done() }}</p>
        <p class="msg err" *ngIf="error()">{{ error() }}</p>
      </div>
    </div>
  `,
  styles: [`
    .logo-card { display: flex; gap: 20px; flex-wrap: wrap; align-items: flex-start; background: var(--soft); border: 1px solid var(--line); border-radius: 12px; padding: 16px; margin: 10px 0 4px; }
    .drop { position: relative; width: 320px; max-width: 100%; height: 160px; box-sizing: border-box; border-radius: 10px; border: 2px dashed #b9cdd2; background: #fff; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 8px; padding: 14px; transition: border-color .15s, background .15s; }
    .drop.dark { background: #0b2f36; }
    .drop.over { border-color: var(--teal); background: #e8f4f5; }
    .drop.dark.over { background: #12434c; }
    .drop img { max-width: 100%; max-height: 100px; object-fit: contain; }
    .drop-hint { font-size: 12px; color: #56656c; text-align: center; }
    .drop.dark .drop-hint { color: #c9d4d9; }
    .drop-hint.new { color: #7a4f0f; font-weight: 600; }
    .drop.dark .drop-hint.new { color: #f3c77a; }
    .side { flex: 1; min-width: 260px; display: flex; flex-direction: column; gap: 10px; }
    .state { display: flex; flex-direction: column; gap: 3px; margin: 0; font-size: 13.5px; color: var(--muted); }
    .state b { font-size: 14.5px; color: var(--ink); }
    .rules { margin: 0; padding-left: 18px; font-size: 13px; color: var(--muted); }
    .actions { display: flex; gap: 8px; flex-wrap: wrap; }
    .confirm { display: flex; flex-direction: column; gap: 8px; padding: 12px; border-radius: 10px; background: #fdf6e7; border: 1px solid #f0d9a8; font-size: 13px; color: var(--ink); }
    .btn { min-height: 40px; padding: 0 16px; border-radius: 10px; font: inherit; font-size: 14px; font-weight: 600; cursor: pointer; border: 1px solid transparent; text-decoration: none; display: inline-flex; align-items: center; }
    .btn.primary { background: var(--teal); color: #fff; }
    .btn.ghost { background: #fff; color: var(--teal); border-color: #b9cdd2; }
    .btn:disabled, .btn.disabled { opacity: .6; pointer-events: none; }
    .btn.danger { color: #b42318; }
    .link { align-self: flex-start; background: none; border: 0; padding: 0; color: var(--teal); font: inherit; font-size: 13px; cursor: pointer; text-decoration: underline; }
    .msg { margin: 0; font-size: 13px; }
    .msg.ok { color: #067647; }
    .msg.err { color: #b42318; }
  `],
})
export class BrandLogoCardComponent implements OnInit, OnDestroy {
  readonly busy = signal(false);
  readonly progress = signal(0);
  readonly dark = signal(false);
  readonly done = signal('');
  readonly error = signal('');
  readonly dragOver = signal(false);
  /** A chosen, dropped or pasted file waiting for "Make this the live logo". */
  readonly pending = signal<{ file: File; url: string; kb: number; size: string } | null>(null);

  constructor(public logo: BrandLogoService, private http: HttpClient, private settings: SettingsService) {}

  ngOnInit(): void {
    this.logo.load(true);
  }

  ngOnDestroy(): void {
    this.clearPending();
  }

  pick(ev: Event): void {
    const input = ev.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = '';
    if (file) this.stage(file);
  }

  onDragOver(ev: DragEvent): void {
    ev.preventDefault();
    if (ev.dataTransfer) ev.dataTransfer.dropEffect = 'copy';
    this.dragOver.set(true);
  }

  onDrop(ev: DragEvent): void {
    ev.preventDefault();
    this.dragOver.set(false);
    if (this.busy()) return;
    const file = ev.dataTransfer?.files?.[0];
    if (file) this.stage(file);
    else this.fail('Drop an image file (PNG or WebP).');
  }

  /** Ctrl/⌘+V anywhere on the page, unless the person is typing in a field. */
  @HostListener('document:paste', ['$event'])
  onPaste(ev: ClipboardEvent): void {
    const t = ev.target as HTMLElement | null;
    if (t && (t.tagName === 'INPUT' || t.tagName === 'TEXTAREA' || t.isContentEditable)) return;
    if (this.busy()) return;
    const items = Array.from(ev.clipboardData?.items ?? []);
    const item = items.find((i) => i.kind === 'file' && i.type.startsWith('image/'));
    const file = item?.getAsFile();
    if (!file) return;
    ev.preventDefault();
    this.stage(file, true);
  }

  async pasteFromClipboard(): Promise<void> {
    this.done.set('');
    this.error.set('');
    const clip = (navigator as Navigator & { clipboard?: Clipboard }).clipboard;
    if (!clip || typeof clip.read !== 'function') {
      this.fail('This browser can’t read the clipboard from a button. Click the page and press Ctrl/⌘+V instead.');
      return;
    }
    try {
      for (const item of await clip.read()) {
        const type = item.types.find((x) => x === 'image/png' || x === 'image/webp') ?? item.types.find((x) => x.startsWith('image/'));
        if (!type) continue;
        const blob = await item.getType(type);
        this.stage(new File([blob], `pasted-logo.${type.split('/')[1]}`, { type }), true);
        return;
      }
      this.fail('There’s no image on the clipboard. Copy the logo image first.');
    } catch {
      this.fail('The browser blocked reading the clipboard. Click the page and press Ctrl/⌘+V instead.');
    }
  }

  private stage(file: File, pasted = false): void {
    this.done.set('');
    this.error.set('');
    if (!['image/png', 'image/webp'].includes(file.type)) {
      this.fail(file.type === 'image/jpeg'
        ? 'That’s a JPG, which can’t have a transparent background. Use a PNG or WebP.'
        : 'Use a PNG or WebP file with a transparent background.');
      return;
    }
    if (file.size > 2 * 1024 * 1024) {
      this.fail('The file is over 2 MB. Export it smaller, about 1200–2000 px wide.');
      return;
    }
    const named = pasted && !file.name ? new File([file], 'pasted-logo.png', { type: file.type }) : file;
    this.clearPending();
    const url = URL.createObjectURL(named);
    this.pending.set({ file: named, url, kb: Math.max(1, Math.round(named.size / 1024)), size: '' });
    const img = new Image();
    img.onload = () => {
      const p = this.pending();
      if (p && p.url === url) this.pending.set({ ...p, size: `${img.naturalWidth}×${img.naturalHeight} px` });
    };
    img.src = url;
  }

  clearPending(): void {
    const p = this.pending();
    if (p) URL.revokeObjectURL(p.url);
    this.pending.set(null);
  }

  confirmUpload(): void {
    const p = this.pending();
    if (!p || this.busy()) return;
    const form = new FormData();
    form.append('file', p.file, p.file.name || 'logo.png');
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
    if (!confirm('Go back to the logo built into the apps?')) return;
    this.busy.set(true);
    this.save({ brand_logo_blob: '', brand_logo_version: String(Date.now()) }, 'Built-in logo restored.');
  }

  private save(values: Record<string, string>, message: string): void {
    this.settings.save(values).subscribe({
      next: () => {
        this.busy.set(false);
        this.clearPending();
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
