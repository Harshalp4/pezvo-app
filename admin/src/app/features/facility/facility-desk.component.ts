import { Component, OnInit, computed, inject, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { Router } from '@angular/router';
import { FacilityI18n } from './facility-i18n';
import { PwaService } from '../../core/pwa.service';
import { FacilityService, FacilityOrder, apiError } from './facility.service';
import { DESK_STYLES, FacilityLangSwitch, FacilityScanBox, onlineSignal } from './facility-shared';

type Tab = 'awaiting' | 'cleaning' | 'ready';

/** Shop desk home: scan anything, take the rider's bag, pick the next order. */
@Component({
  selector: 'app-facility-desk',
  standalone: true,
  imports: [CommonModule, FormsModule, FacilityLangSwitch, FacilityScanBox],
  template: `
    <div class="page">
      <div class="head">
        <div>
          <h1>{{ t('deskTitle') }}</h1>
          <p class="sub">{{ t('deskSub') }}</p>
        </div>
        <div class="head-actions">
          @if (pwa.canInstall()) { <button class="install" (click)="pwa.install()">⬇ {{ t('installApp') }}</button> }
          <fd-lang />
        </div>
      </div>
      @if (pwa.iosHint() && !pwa.installed()) { <p class="hint ios">{{ t('installIos') }}</p> }
      @if (!online()) { <div class="offline">{{ t('offline') }}</div> }

      <div class="top">
        <div class="card">
          <h2>{{ t('scanLabel') }}</h2>
          <p class="hint">{{ t('scanHint') }}</p>
          <fd-scan-box [busy]="scanning()" (code)="onScan($event)" />
          @if (scanMsg()) { <div class="msg" role="status" [class.ok]="scanMsg()!.ok" [class.bad]="!scanMsg()!.ok">{{ scanMsg()!.text }}</div> }
        </div>
        <div class="card">
          <h2>{{ t('dropTitle') }}</h2>
          <p class="hint">{{ t('dropHint') }}</p>
          <div class="row">
            <input class="otp" inputmode="numeric" maxlength="4" [(ngModel)]="otp" (keydown.enter)="verifyDrop()" placeholder="0000" />
            <button class="btn" type="button" [disabled]="otp.length !== 4 || dropBusy()" (click)="verifyDrop()">{{ t('dropBtn') }}</button>
          </div>
          @if (dropMsg()) { <div class="msg" [class.ok]="dropMsg()!.ok" [class.bad]="!dropMsg()!.ok">{{ dropMsg()!.text }}</div> }
        </div>
      </div>

      <div class="card">
        <div class="row between">
          <div class="tabs">
            @for (x of tabs; track x.key) {
              <button type="button" [class.on]="tab() === x.key" (click)="tab.set(x.key)">
                {{ t(x.label) }} <span class="count">{{ counts()[x.key] }}</span>
              </button>
            }
          </div>
          <button class="btn ghost" type="button" (click)="load()">{{ t('refresh') }}</button>
        </div>
        @if (loading()) { <p class="muted">{{ t('loading') }}</p> }
        @else if (loadError()) {
          <div class="msg bad">{{ loadError() }} <button class="btn ghost" (click)="load()">{{ t('retry') }}</button></div>
        } @else if (visible().length === 0) {
          <p class="muted empty">{{ t('empty') }}</p>
        } @else {
          <div class="list">
            @for (o of visible(); track o.id) {
              <button type="button" class="order" (click)="open(o.id)">
                <div class="row between">
                  <b class="num">#{{ o.orderNumber }}</b>
                  <span class="chip teal">{{ i18n.stage(o.status) }}</span>
                </div>
                <div class="name">{{ o.customerName }}</div>
                <div class="meta">
                  @if (o.isAwaitingCount) { <span class="chip amber">{{ t('notCounted') }}</span> }
                  @else { <span>{{ t('items', { n: o.garmentCount }) }}</span> }
                  @if (o.isUrgent) { <span class="chip red">{{ t('urgent') }}</span> }
                  @if (o.isExpressDelivery) { <span class="chip amber">{{ t('express') }}</span> }
                  @if (o.garmentTrackingEnabled) { <span class="chip green">{{ t('tagged') }}</span> }
                </div>
                <div class="muted small">{{ o.serviceNames.join(', ') }}</div>
              </button>
            }
          </div>
        }
      </div>
    </div>
  `,
  styles: [DESK_STYLES, `
    .head-actions { display: flex; gap: 10px; align-items: center; flex-wrap: wrap; }
    .install { min-height: 44px; padding: 0 16px; border-radius: 10px; border: 1px solid #044F60; background: #fff; color: #044F60; font: inherit; font-weight: 600; cursor: pointer; }
    .hint.ios { margin: 0 0 12px; }
    .top { display: grid; grid-template-columns: minmax(0, 3fr) minmax(0, 2fr); gap: 16px; }
    @media (max-width: 900px) { .top { grid-template-columns: minmax(0, 1fr); } }
    .otp { width: 140px; font-size: 26px; letter-spacing: 8px; text-align: center; }
    .between { justify-content: space-between; }
    .tabs { display: flex; gap: 6px; flex-wrap: wrap; }
    .tabs button { font: inherit; font-weight: 700; font-size: 15px; border: 1px solid #c4d3d5; background: #fff; color: #10282d; border-radius: 999px; padding: 9px 16px; cursor: pointer; min-height: 44px; }
    .tabs button.on { background: #044f60; color: #fff; border-color: #044f60; }
    .count { margin-left: 4px; opacity: .75; }
    .list { display: grid; grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); gap: 12px; margin-top: 14px; }
    .order { text-align: left; font: inherit; background: #fff; border: 1px solid #dbe5e6; border-radius: 12px; padding: 14px; cursor: pointer; display: flex; flex-direction: column; gap: 6px; color: #10282d; }
    .order:hover, .order:focus { border-color: #044f60; box-shadow: 0 0 0 3px #d6eef2; outline: none; }
    .num { font-size: 15px; } .name { font-size: 17px; font-weight: 700; }
    .meta { display: flex; gap: 6px; flex-wrap: wrap; align-items: center; font-size: 14px; }
    .small { font-size: 13px; } .empty { padding: 20px 0; }
  `],
})
export class FacilityDeskComponent implements OnInit {
  i18n = inject(FacilityI18n);
  pwa = inject(PwaService);
  private api = inject(FacilityService);
  private router = inject(Router);
  t = (k: string, v?: Record<string, string | number>) => this.i18n.t(k, v);

  online = onlineSignal();
  orders = signal<FacilityOrder[]>([]);
  loading = signal(true);
  loadError = signal('');
  tab = signal<Tab>('awaiting');
  tabs: { key: Tab; label: string }[] = [
    { key: 'awaiting', label: 'tabAwaiting' },
    { key: 'cleaning', label: 'tabCleaning' },
    { key: 'ready', label: 'tabReady' },
  ];
  scanning = signal(false);
  scanMsg = signal<{ ok: boolean; text: string } | null>(null);
  otp = '';
  dropBusy = signal(false);
  dropMsg = signal<{ ok: boolean; text: string } | null>(null);

  private bucket(o: FacilityOrder): Tab {
    if (o.status === 'PickedUp' || o.status === 'AtFacility') return 'awaiting';
    if (o.status === 'Ready' || o.status === 'ReadyForDelivery') return 'ready';
    return 'cleaning';
  }
  visible = computed(() => this.orders().filter((o) => this.bucket(o) === this.tab()));
  counts = computed(() => {
    const c: Record<Tab, number> = { awaiting: 0, cleaning: 0, ready: 0 };
    for (const o of this.orders()) c[this.bucket(o)]++;
    return c;
  });

  ngOnInit() {
    this.load();
  }

  load() {
    this.loading.set(true);
    this.loadError.set('');
    this.api.orders().subscribe({
      next: (o) => { this.orders.set(o); this.loading.set(false); },
      error: (e) => { this.loadError.set(`${this.t('errGeneric')} ${apiError(e, '')}`); this.loading.set(false); },
    });
  }

  open(id: string) {
    this.router.navigate(['/facility', id]);
  }

  onScan(code: string) {
    this.scanning.set(true);
    this.scanMsg.set(null);
    this.api.scan(code).subscribe({
      next: (r) => {
        this.scanning.set(false);
        if (r.kind === 'piece' && r.piece) this.router.navigate(['/facility/garment', r.piece.id]);
        else if (r.kind === 'order' && r.orderId) this.open(r.orderId);
        else this.scanMsg.set({ ok: false, text: this.t(r.kind === 'not_found' ? 'oNotFound' : r.kind === 'unsupported' ? 'oUnsupported' : 'oInvalid') });
      },
      error: (e) => { this.scanning.set(false); this.scanMsg.set({ ok: false, text: `${this.t('errGeneric')} ${apiError(e, '')}` }); },
    });
  }

  verifyDrop() {
    if (this.otp.length !== 4) return;
    this.dropBusy.set(true);
    this.dropMsg.set(null);
    this.api.verifyDrop(this.otp).subscribe({
      next: (d) => {
        this.dropBusy.set(false);
        this.otp = '';
        this.dropMsg.set({ ok: true, text: this.t('dropOk', { order: d.orderNumber }) });
        this.load();
      },
      error: (e) => { this.dropBusy.set(false); this.dropMsg.set({ ok: false, text: `${this.t('errGeneric')} ${apiError(e, '')}` }); },
    });
  }
}
