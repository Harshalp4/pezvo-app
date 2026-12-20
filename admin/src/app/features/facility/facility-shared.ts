import {
  AfterViewInit, Component, ElementRef, EventEmitter, Input, OnDestroy, Output, ViewChild, inject, signal,
} from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { BrowserQRCodeReader, IScannerControls } from '@zxing/browser';
import * as QRCode from 'qrcode';
import { FacilityI18n, Lang } from './facility-i18n';
import { FacilityService, Piece, apiError, newIdempotencyKey } from './facility.service';

/** Shared look for the facility desk pages: large touch targets for a shop tablet. */
export const DESK_STYLES = `
  :host { display: block; color: #10282d; }
  .page { padding: 20px 24px 40px; max-width: 1240px; }
  .head { display: flex; align-items: flex-start; justify-content: space-between; gap: 16px; flex-wrap: wrap; margin-bottom: 16px; }
  h1 { margin: 0; font-size: 26px; color: var(--text-strong); }
  .sub { margin: 4px 0 0; color: var(--text-muted); }
  .card { background: #fff; border: 1px solid #dbe5e6; border-radius: 14px; padding: 18px; margin-bottom: 16px; }
  h2 { margin: 0 0 6px; font-size: 18px; }
  .hint { color: #5a6d71; margin: 0 0 12px; font-size: 14px; }
  .row { display: flex; gap: 10px; align-items: center; flex-wrap: wrap; }
  .grow { flex: 1 1 260px; min-width: 0; }
  input, select, textarea { font: inherit; font-size: 16px; padding: 11px 12px; border: 1px solid #c4d3d5; border-radius: 10px; background: #fff; color: #10282d; width: 100%; }
  input:focus, select:focus, textarea:focus { outline: 3px solid #9fd3dc; border-color: #044f60; }
  .btn { font: inherit; font-size: 15px; font-weight: 700; border-radius: 10px; padding: 11px 18px; min-height: 46px; cursor: pointer; border: 1px solid #044f60; background: #044f60; color: #fff; white-space: nowrap; }
  .btn:disabled { opacity: .45; cursor: not-allowed; }
  .btn.ghost { background: #fff; color: #044f60; }
  .btn.green { background: #0f7a52; border-color: #0f7a52; }
  .btn.amber { background: #b86e00; border-color: #b86e00; }
  .btn.red { background: #fff; color: #b42318; border-color: #e3b4ae; }
  .btn.big { font-size: 17px; padding: 14px 22px; min-height: 54px; }
  .chip { display: inline-block; font-size: 12.5px; font-weight: 700; padding: 3px 10px; border-radius: 999px; white-space: nowrap; }
  .chip.muted { background: #eef2f3; color: #5a6d71; } .chip.green { background: #e3f4ec; color: #0f7a52; }
  .chip.amber { background: #fdf1df; color: #9a5b00; } .chip.red { background: #fdecea; color: #b42318; }
  .chip.teal { background: #e3f0f3; color: #044f60; }
  .msg { border-radius: 10px; padding: 12px 14px; font-weight: 600; margin: 10px 0; }
  .msg.ok { background: #e3f4ec; color: #0b5e3f; border: 1px solid #a8dcc4; }
  .msg.bad { background: #fdecea; color: #8f1d14; border: 1px solid #f1b8b1; }
  .msg.warn { background: #fdf1df; color: #7a4800; border: 1px solid #f0cf9c; }
  .msg small { display: block; font-weight: 400; opacity: .8; margin-top: 2px; }
  .muted { color: #5a6d71; }
  table { width: 100%; border-collapse: collapse; }
  th, td { text-align: left; padding: 10px 8px; border-bottom: 1px solid #e6eded; vertical-align: middle; }
  th { font-size: 12.5px; color: #5a6d71; font-weight: 700; }
  .scroll { overflow-x: auto; }
  .toast { position: fixed; top: 16px; left: 50%; transform: translateX(-50%); z-index: 900; min-width: 300px; max-width: min(640px, 92vw); box-shadow: 0 8px 24px rgba(0,0,0,.25); }
  .offline { background: #b42318; color: #fff; padding: 10px 14px; border-radius: 10px; font-weight: 700; margin-bottom: 12px; }
  a.link { color: #044f60; font-weight: 700; text-decoration: none; cursor: pointer; }
  @media (max-width: 700px) { .page { padding: 14px; } }
`;

// ── Language switch ────────────────────────────────────────────────────────
@Component({
  selector: 'fd-lang',
  standalone: true,
  imports: [CommonModule],
  template: `
    <div class="lang" role="group" aria-label="Language">
      @for (l of i18n.langs; track l) {
        <button type="button" [class.on]="i18n.lang() === l" (click)="i18n.set(l)">{{ i18n.name(l) }}</button>
      }
    </div>
  `,
  styles: [`
    .lang { display: inline-flex; background: rgba(var(--line-rgb), .14); border-radius: 999px; padding: 4px; gap: 2px; }
    button { font: inherit; font-size: 14px; font-weight: 700; border: 0; background: transparent; color: var(--text-soft); padding: 8px 14px; border-radius: 999px; cursor: pointer; min-height: 40px; }
    button.on { background: #fff; color: #044f60; }
  `],
})
export class FacilityLangSwitch {
  i18n = inject(FacilityI18n);
}

// ── Online state ───────────────────────────────────────────────────────────
export function onlineSignal() {
  const s = signal(typeof navigator === 'undefined' ? true : navigator.onLine);
  if (typeof window !== 'undefined') {
    window.addEventListener('online', () => s.set(true));
    window.addEventListener('offline', () => s.set(false));
  }
  return s;
}

// ── Scan box: USB scanner (types + Enter), typing, or camera ───────────────
@Component({
  selector: 'fd-scan-box',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="row">
      <input #box class="grow code" [placeholder]="placeholder || i18n.t('scanPh')" [(ngModel)]="value"
        (keydown.enter)="submit()" autocomplete="off" autocapitalize="characters" spellcheck="false" />
      <button class="btn" type="button" (click)="submit()" [disabled]="!value.trim()">{{ i18n.t('find') }}</button>
      <button class="btn ghost" type="button" (click)="toggleCamera()">{{ cameraOn() ? i18n.t('stopCamera') : i18n.t('camera') }}</button>
    </div>
    @if (cameraOn()) {
      <div class="cam"><video #video muted playsinline></video><div class="frame"></div></div>
    }
    @if (cameraError()) { <div class="msg warn">{{ i18n.t('cameraOff') }}</div> }
  `,
  styles: [DESK_STYLES, `
    .code { font-size: 18px; letter-spacing: .5px; }
    .cam { position: relative; margin-top: 12px; max-width: 420px; border-radius: 14px; overflow: hidden; background: #000; }
    video { width: 100%; display: block; aspect-ratio: 4/3; object-fit: cover; }
    .frame { position: absolute; inset: 18%; border: 3px solid #fff; border-radius: 14px; pointer-events: none; }
  `],
})
export class FacilityScanBox implements AfterViewInit, OnDestroy {
  i18n = inject(FacilityI18n);
  @Input() placeholder = '';
  @Input() autofocus = true;
  @Input() busy = false;
  @Output() code = new EventEmitter<string>();
  @ViewChild('box') box?: ElementRef<HTMLInputElement>;
  @ViewChild('video') video?: ElementRef<HTMLVideoElement>;
  value = '';
  cameraOn = signal(false);
  cameraError = signal(false);
  private controls?: IScannerControls;
  private last = '';
  private lastAt = 0;

  // Scanner input anywhere on the page (see onDocKey).
  private static active: FacilityScanBox[] = [];
  private burst = '';
  private burstAt = 0;
  private readonly keyHandler = (e: KeyboardEvent) => this.onDocKey(e);

  ngAfterViewInit() {
    if (this.autofocus) setTimeout(() => this.focus(), 50);
    FacilityScanBox.active.push(this);
    document.addEventListener('keydown', this.keyHandler, true);
  }

  ngOnDestroy() {
    this.controls?.stop();
    document.removeEventListener('keydown', this.keyHandler, true);
    FacilityScanBox.active = FacilityScanBox.active.filter(b => b !== this);
  }

  /**
   * A USB/Bluetooth scanner types the code very fast and presses Enter. When
   * the cursor is NOT in the scan box we still catch it:
   * - focus on a button, link, dropdown or nothing: a fast burst (keys < 80 ms
   *   apart) ending in Enter is taken as a scan. Slow human typing is ignored.
   * - focus in another text field (notes, colour…): if what was just typed
   *   ends in a Pezvo tag code, it's moved out of that field and scanned.
   * Only the most recently shown scan box listens.
   */
  private onDocKey(e: KeyboardEvent) {
    const list = FacilityScanBox.active;
    if (list[list.length - 1] !== this) return;
    if (e.ctrlKey || e.metaKey || e.altKey || e.isComposing) return;
    const t = e.target as HTMLElement | null;
    if (t && t === this.box?.nativeElement) return; // the box handles itself

    const textField = !!t && (t.isContentEditable || t.tagName === 'TEXTAREA' ||
      (t.tagName === 'INPUT' && !['button', 'submit', 'checkbox', 'radio', 'range', 'file', 'color'].includes((t as HTMLInputElement).type)));

    if (textField) {
      if (e.key !== 'Enter') return;
      const el = t as HTMLInputElement | HTMLTextAreaElement;
      const m = /pezvo:v1:piece:[0-9a-f]{32}$/i.exec(el.value ?? '');
      if (!m) return;
      e.preventDefault();
      e.stopPropagation();
      el.value = el.value.slice(0, m.index);
      el.dispatchEvent(new Event('input', { bubbles: true }));
      this.code.emit(m[0]);
      return;
    }

    const now = Date.now();
    if (now - this.burstAt > 80) this.burst = '';
    if (e.key === 'Enter') {
      const code = this.burst;
      this.burst = '';
      if (code.length >= 4 && now - this.burstAt <= 80) {
        e.preventDefault(); // don't also click the focused button
        e.stopPropagation();
        this.code.emit(code);
        this.focus();
      }
      return;
    }
    if (e.key.length === 1 && e.key !== ' ') {
      this.burst += e.key;
      this.burstAt = now;
      e.preventDefault(); // stop dropdown type-ahead from changing a selection
    }
  }

  focus() {
    this.box?.nativeElement.focus();
  }

  /** Never locks: a fast scanner can send the next code while the last is checked. */
  submit() {
    const v = (this.box?.nativeElement.value ?? this.value).trim();
    this.value = '';
    if (this.box) this.box.nativeElement.value = '';
    if (v) this.code.emit(v);
    setTimeout(() => this.focus(), 0);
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
          if (text === this.last && now - this.lastAt < 3000) return; // same tag still in view
          this.last = text;
          this.lastAt = now;
          this.code.emit(text);
        });
      } catch {
        this.cameraOn.set(false);
        this.cameraError.set(true);
      }
    }, 0);
  }
}

// ── Label printing (browser → the computer's label printer driver) ─────────
export interface LabelSize { w: number; h: number }
export const LABEL_SIZES: LabelSize[] = [{ w: 50, h: 25 }, { w: 50, h: 30 }, { w: 40, h: 30 }, { w: 38, h: 25 }];
const SIZE_KEY = 'pezvo_label_size';

function plain(s: string) {
  return s.replace(/[<>&"]/g, '');
}

@Component({
  selector: 'fd-label-print',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="overlay" (click)="close(false)">
      <div class="sheet" (click)="$event.stopPropagation()">
        <h2>{{ i18n.t('printTitle') }} · {{ pieces.length }}</h2>
        <p class="hint">{{ i18n.t('printNote') }}</p>
        <div class="row">
          <label class="grow">{{ i18n.t('labelSize') }}
            <select [(ngModel)]="sizeIdx" (ngModelChange)="saveSize()">
              @for (s of sizes; track $index) { <option [ngValue]="$index">{{ s.w }} × {{ s.h }} mm</option> }
            </select>
          </label>
        </div>
        @if (needsReason) {
          <div class="reasons">
            <div class="muted">{{ i18n.t('reprintWhy') }}</div>
            <div class="row">
              @for (r of reasons; track r) {
                <button type="button" class="btn ghost" [class.picked]="reason === i18n.t(r)" (click)="reason = i18n.t(r)">{{ i18n.t(r) }}</button>
              }
            </div>
          </div>
        }
        <div class="preview">
          @for (p of pieces; track p.id) {
            <div class="label" [style.width.mm]="sizes[sizeIdx].w" [style.height.mm]="sizes[sizeIdx].h">
              @if (qr[p.id]) { <img [src]="qr[p.id]" alt="" /> }
              <div class="txt"><small>PEZVO</small><b>{{ p.pieceCode }}</b><small>#{{ p.orderNumber }}</small><small>{{ desc(p) }}</small></div>
            </div>
          }
        </div>
        @if (error) { <div class="msg bad">{{ error }}</div> }
        @if (!asked) {
          <div class="row end">
            <button class="btn ghost" type="button" (click)="close(false)">{{ i18n.t('cancel') }}</button>
            <button class="btn big" type="button" [disabled]="needsReason && !reason" (click)="print()">{{ i18n.t('printNow') }}</button>
          </div>
        } @else {
          <div class="ask">
            <b>{{ i18n.t('printAsk') }}</b>
            <div class="row end">
              <button class="btn red" type="button" [disabled]="saving" (click)="record(false)">{{ i18n.t('printNo') }}</button>
              <button class="btn green big" type="button" [disabled]="saving" (click)="record(true)">{{ i18n.t('printYes') }}</button>
            </div>
          </div>
        }
      </div>
    </div>
  `,
  styles: [DESK_STYLES, `
    .overlay { position: fixed; inset: 0; background: rgba(2,20,25,.6); z-index: 1000; display: grid; place-items: center; padding: 16px; }
    .sheet { background: #fff; border-radius: 16px; padding: 20px; width: min(720px, 100%); max-height: 92vh; overflow: auto; }
    .preview { display: flex; flex-wrap: wrap; gap: 10px; background: #f3f6f6; border-radius: 12px; padding: 12px; margin: 12px 0; max-height: 300px; overflow: auto; }
    .label { background: #fff; color: #000; border: 1px dashed #9aa; display: flex; gap: 2mm; align-items: center; padding: 1.5mm; box-sizing: border-box; overflow: hidden; }
    .label img { height: 100%; aspect-ratio: 1; }
    .txt { display: flex; flex-direction: column; min-width: 0; line-height: 1.15; }
    .txt b { font-size: 4.2mm; } .txt small { font-size: 2.2mm; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .end { justify-content: flex-end; margin-top: 8px; }
    .ask { background: #f3f8f8; border-radius: 12px; padding: 14px; }
    .reasons { margin-top: 12px; } .picked { background: #044f60 !important; color: #fff !important; }
    label { display: flex; flex-direction: column; gap: 4px; font-size: 13px; color: #5a6d71; }
  `],
})
export class FacilityLabelPrint {
  i18n = inject(FacilityI18n);
  private api = inject(FacilityService);
  @Input({ required: true }) pieces: Piece[] = [];
  @Output() done = new EventEmitter<boolean>();
  sizes = LABEL_SIZES;
  sizeIdx = 0;
  qr: Record<string, string> = {};
  asked = false;
  saving = false;
  error = '';
  reason = '';
  reasons = ['rLost', 'rDamaged', 'rUnreadable', 'rFell'];
  private key = newIdempotencyKey();

  get needsReason() {
    return this.pieces.some((p) => p.printCount > 0);
  }

  async ngOnInit() {
    try {
      const v = Number(localStorage.getItem(SIZE_KEY));
      if (v >= 0 && v < LABEL_SIZES.length) this.sizeIdx = v;
    } catch {}
    for (const p of this.pieces) {
      this.qr[p.id] = await QRCode.toDataURL(p.payload, { errorCorrectionLevel: 'M', margin: 0, width: 240 });
    }
  }

  saveSize() {
    try { localStorage.setItem(SIZE_KEY, String(this.sizeIdx)); } catch {}
  }

  desc(p: Piece) {
    return [p.componentLabel ?? p.description ?? p.garmentTypeName ?? p.serviceName, p.colour].filter(Boolean).join(', ') + ' · ' + p.routeAbbrev;
  }

  /** Opens the labels in a print window sized to the label stock. */
  print() {
    const s = this.sizes[this.sizeIdx];
    const labels = this.pieces.map((p) => `
      <div class="l"><img src="${this.qr[p.id]}"><div class="t"><small>PEZVO</small><b>${plain(p.pieceCode)}</b>
      <small>#${plain(p.orderNumber)}</small><small>${plain(this.desc(p))}</small></div></div>`).join('');
    const html = `<!doctype html><html><head><meta charset="utf-8"><title>Pezvo labels</title><style>
      @page { size: ${s.w}mm ${s.h}mm; margin: 0; }
      html,body { margin:0; padding:0; font-family: Arial, Helvetica, sans-serif; }
      .l { width:${s.w}mm; height:${s.h}mm; box-sizing:border-box; padding:1.5mm; display:flex; gap:2mm; align-items:center; page-break-after:always; overflow:hidden; }
      .l img { height:100%; aspect-ratio:1; }
      .t { display:flex; flex-direction:column; min-width:0; line-height:1.15; }
      .t b { font-size:${(s.h / 25 * 4.4).toFixed(1)}mm; } .t small { font-size:${(s.h / 25 * 2.3).toFixed(1)}mm; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
    </style></head><body>${labels}<script>window.onload=function(){setTimeout(function(){window.print();},250);};<\/script></body></html>`;
    const w = window.open('', '_blank', 'width=480,height=360');
    if (!w) {
      this.error = this.i18n.t('errGeneric');
      return;
    }
    w.document.open();
    w.document.write(html);
    w.document.close();
    this.asked = true;
  }

  record(ok: boolean) {
    this.saving = true;
    this.error = '';
    this.api
      .recordPrint(this.pieces.map((p) => p.id), ok, this.key, this.needsReason ? this.reason : undefined, ok ? undefined : 'Staff said labels did not print')
      .subscribe({
        next: () => this.done.emit(ok),
        error: (e) => {
          this.saving = false; // same key on retry → recorded once
          this.error = `${this.i18n.t('errGeneric')} ${apiError(e, '')}`.trim();
        },
      });
  }

  close(_ok: boolean) {
    if (!this.saving) this.done.emit(false);
  }
}

export type { Lang };

// ── Bag label (one per order bag: QR of the order + big order number) ──────
export interface BagLabelData {
  orderNumber: string;
  payload: string;
  customerFirstName: string | null;
  garmentCount: number;
  careLabel: string | null;
  isExpressDelivery: boolean;
  pickupDateLabel: string | null;
}

/** Label size index last used on this computer (shared with garment tags). */
export function savedLabelSizeIdx(): number {
  try {
    const v = Number(localStorage.getItem(SIZE_KEY));
    if (Number.isInteger(v) && v >= 0 && v < LABEL_SIZES.length) return v;
  } catch {}
  return 0;
}

export function saveLabelSizeIdx(idx: number) {
  try { localStorage.setItem(SIZE_KEY, String(idx)); } catch {}
}

/** Open the print window straight from the click (before any await) so pop-up blockers allow it. */
export function openLabelWindow(): Window | null {
  const w = window.open('', '_blank', 'width=480,height=360');
  w?.document.write('<p style="font-family:Arial;padding:12px">Preparing label…</p>');
  return w;
}

/**
 * Prints one bag label sized to the label stock, into `win` (see openLabelWindow)
 * or a new window. Returns false when the browser blocked the window.
 */
export async function printBagLabel(b: BagLabelData, size: LabelSize = LABEL_SIZES[savedLabelSizeIdx()], win?: Window | null): Promise<boolean> {
  const w = win ?? window.open('', '_blank', 'width=480,height=360');
  if (!w || w.closed) return false;
  const qr = await QRCode.toDataURL(b.payload, { errorCorrectionLevel: 'M', margin: 0, width: 300 });
  const s = size;
  const num = plain(b.orderNumber);
  // Text column ≈ label width − QR (label height) − padding; fit the number on one line.
  const textW = Math.max(10, s.w - s.h - 5);
  const numMm = Math.min(s.h * 0.22, textW / Math.max(6, num.length * 0.58)).toFixed(1);
  const small = (s.h / 25 * 2.4).toFixed(1);
  const n = Math.max(0, b.garmentCount || 0);
  const marks = [b.careLabel ? plain(b.careLabel) : '', b.isExpressDelivery && b.careLabel !== 'EXPRESS' ? 'EXPRESS DELIVERY' : '']
    .filter(Boolean).join(' · ');
  const html = `<!doctype html><html><head><meta charset="utf-8"><title>Pezvo bag label</title><style>
    @page { size: ${s.w}mm ${s.h}mm; margin: 0; }
    html,body { margin:0; padding:0; font-family: Arial, Helvetica, sans-serif; color:#000; }
    .l { width:${s.w}mm; height:${s.h}mm; box-sizing:border-box; padding:1.5mm; display:flex; gap:1.5mm; align-items:center; overflow:hidden; }
    .l img { height:100%; aspect-ratio:1; }
    .t { display:flex; flex-direction:column; min-width:0; line-height:1.12; }
    .t b.n { font-size:${numMm}mm; white-space:nowrap; letter-spacing:-.1mm; }
    .t small { font-size:${small}mm; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
    .t .m { font-size:${small}mm; font-weight:700; background:#000; color:#fff; padding:0 1mm; align-self:flex-start; margin-top:.4mm; -webkit-print-color-adjust:exact; print-color-adjust:exact; }
  </style></head><body><div class="l"><img src="${qr}"><div class="t">
    <small>PEZVO · BAG</small>
    <b class="n">${num}</b>
    <small><b>${plain(b.customerFirstName || '')}</b>${b.customerFirstName ? ' · ' : ''}${n} garment${n === 1 ? '' : 's'}</small>
    ${b.pickupDateLabel ? `<small>Picked up ${plain(b.pickupDateLabel)}</small>` : ''}
    ${marks ? `<span class="m">${marks}</span>` : ''}
  </div></div><script>window.onload=function(){setTimeout(function(){window.print();},250);};<\/script></body></html>`;
  w.document.open();
  w.document.write(html);
  w.document.close();
  return true;
}
