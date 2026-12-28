import {
  AfterViewInit,
  Component,
  DestroyRef,
  ElementRef,
  HostListener,
  ViewChild,
  inject,
  signal,
} from '@angular/core';
import { CommonModule, DatePipe } from '@angular/common';
import { BrowserQRCodeReader, IScannerControls } from '@zxing/browser';
import { ActivatedRoute } from '@angular/router';
import { LookupResult, LookupService } from './lookup.service';
import { LookupResultComponent } from './lookup-result.component';

interface RecentScan {
  code: string;
  label: string;
  ok: boolean;
  at: Date;
}

/**
 * Scan lookup: scan or type any Pezvo code (garment tag QR, printed G-code,
 * order number) and see the parent order with everything linked to it.
 * USB/Bluetooth scanners type the code + Enter, so Enter submits; after a
 * result the box text is selected so the next scan simply replaces it.
 */
@Component({
  selector: 'app-lookup-page',
  standalone: true,
  imports: [CommonModule, DatePipe, LookupResultComponent],
  templateUrl: './lookup-page.component.html',
  styleUrl: './lookup-page.component.scss',
})
export class LookupPageComponent implements AfterViewInit {
  private api = inject(LookupService);
  private route = inject(ActivatedRoute);
  private destroyRef = inject(DestroyRef);

  @ViewChild('box') private box?: ElementRef<HTMLInputElement>;
  @ViewChild('video') private video?: ElementRef<HTMLVideoElement>;

  readonly busy = signal(false);
  readonly result = signal<LookupResult | null>(null);
  readonly error = signal<string | null>(null);
  readonly recent = signal<RecentScan[]>([]);
  readonly cameraOn = signal(false);
  readonly cameraError = signal(false);
  readonly viewer = signal<string | null>(null);
  /** Result line after Mark found / Confirm lost on the shown order. */
  readonly notice = signal<string | null>(null);

  private controls?: IScannerControls;
  private lastCam = '';
  private lastCamAt = 0;
  private burst = '';
  private burstAt = 0;

  constructor() {
    this.destroyRef.onDestroy(() => this.controls?.stop());
  }

  ngAfterViewInit(): void {
    // ?code=PZV-… (e.g. from the Customers home search) looks it up straight away.
    const code = this.route.snapshot.queryParamMap.get('code')?.trim();
    setTimeout(() => (code ? this.submit(code) : this.focus()), 0);
  }

  focus(select = false) {
    const el = this.box?.nativeElement;
    if (!el) return;
    el.focus();
    if (select) el.select();
  }

  submit(raw?: string) {
    const code = (raw ?? this.box?.nativeElement.value ?? '').trim();
    if (!code || this.busy()) return;
    if (this.box) this.box.nativeElement.value = code;
    this.busy.set(true);
    this.error.set(null);
    this.notice.set(null);
    this.api.lookup(code).subscribe({
      next: (r) => {
        this.busy.set(false);
        this.result.set(r);
        this.beep(r.found);
        this.remember(code, r.found ? `${r.order!.orderNumber}${r.matched?.kind === 'piece' ? ' · ' + r.matched.code : ''}` : r.message, r.found);
        setTimeout(() => this.focus(true), 0);
      },
      error: (e) => {
        this.busy.set(false);
        this.result.set(null);
        const msg = e?.status === 403 ? 'You don\u2019t have permission to look up orders.' : e?.error?.message || 'Could not look up this code. Check the connection and try again.';
        this.error.set(msg);
        this.beep(false);
        setTimeout(() => this.focus(true), 0);
      },
    });
  }

  /**
   * After Mark found / Confirm lost: look the order up again by its order
   * number (not the tag, so a re-lookup never acts on a tag by itself).
   */
  refresh(message: string) {
    const num = this.result()?.order?.orderNumber;
    this.notice.set(message);
    if (!num) return;
    this.api.lookup(num).subscribe({
      next: (r) => {
        if (r.found) this.result.set(r);
      },
      error: () => {},
    });
  }

  reopen(r: RecentScan) {
    this.submit(r.code);
  }

  private remember(code: string, label: string, ok: boolean) {
    const rest = this.recent().filter((x) => x.code.toUpperCase() !== code.toUpperCase());
    this.recent.set([{ code, label, ok, at: new Date() }, ...rest].slice(0, 10));
  }

  /** Scanner typed while focus was elsewhere on the page: catch the fast burst. */
  @HostListener('document:keydown', ['$event'])
  onDocKey(e: KeyboardEvent) {
    if (this.viewer() && e.key === 'Escape') { this.viewer.set(null); return; }
    if (e.ctrlKey || e.metaKey || e.altKey || e.isComposing) return;
    const t = e.target as HTMLElement | null;
    if (t && (t === this.box?.nativeElement || t.tagName === 'INPUT' || t.tagName === 'TEXTAREA' || t.isContentEditable)) return;
    const now = Date.now();
    if (now - this.burstAt > 80) this.burst = '';
    if (e.key === 'Enter') {
      const code = this.burst;
      this.burst = '';
      if (code.length >= 4 && now - this.burstAt <= 80) {
        e.preventDefault();
        this.submit(code);
      }
      return;
    }
    if (e.key.length === 1) {
      this.burst += e.key;
      this.burstAt = now;
    }
  }

  async toggleCamera() {
    if (this.cameraOn()) {
      this.controls?.stop();
      this.cameraOn.set(false);
      return;
    }
    this.cameraError.set(false);
    this.cameraOn.set(true);
    setTimeout(async () => {
      try {
        const reader = new BrowserQRCodeReader();
        this.controls = await reader.decodeFromVideoDevice(undefined, this.video!.nativeElement, (res) => {
          if (!res) return;
          const text = res.getText();
          const now = Date.now();
          if (text === this.lastCam && now - this.lastCamAt < 3000) return; // same tag still in view
          this.lastCam = text;
          this.lastCamAt = now;
          this.submit(text);
        });
      } catch {
        this.cameraOn.set(false);
        this.cameraError.set(true);
      }
    }, 0);
  }

  open(url: string) {
    this.viewer.set(url);
  }

  private beep(ok: boolean) {
    try {
      const ctx = new AudioContext();
      const o = ctx.createOscillator();
      o.frequency.value = ok ? 880 : 220;
      o.connect(ctx.destination);
      o.start();
      o.stop(ctx.currentTime + (ok ? 0.08 : 0.3));
    } catch {}
  }
}
