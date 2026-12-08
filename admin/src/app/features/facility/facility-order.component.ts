import { Component, OnInit, ViewChild, computed, inject, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, Router, RouterLink } from '@angular/router';
import { forkJoin } from 'rxjs';
import { FacilityI18n } from './facility-i18n';
import {
  BillLine, CatalogService, Discrepancy, FacilityOrderDetail, FacilityService, GarmentOrder, Piece,
  apiError, newIdempotencyKey, tagLabel,
} from './facility.service';
import { DESK_STYLES, FacilityLabelPrint, FacilityLangSwitch, FacilityScanBox, onlineSignal } from './facility-shared';

interface Feed { ok: boolean; text: string; at: Date }
const STAGES = ['AtFacility', 'Washing', 'Ironing', 'Ready'];

/**
 * One order at the desk. Steps in order: count the bag → create tags →
 * print → stick and scan → release → move through cleaning stages.
 * Everything is re-checked by the server; the buttons only show what it allows.
 */
@Component({
  selector: 'app-facility-order',
  standalone: true,
  imports: [CommonModule, FormsModule, RouterLink, FacilityLangSwitch, FacilityScanBox, FacilityLabelPrint],
  template: `
    <div class="page">
      <div class="head">
        <div>
          <a class="back" routerLink="/facility">← {{ t('backToDesk') }}</a>
          <h1>#{{ g()?.orderNumber || detail()?.orderNumber || '' }}</h1>
          @if (detail(); as d) {
            <p class="sub">{{ d.customerName || t('customer') }} · {{ i18n.stage(d.status) }}</p>
          }
        </div>
        <fd-lang />
      </div>
      @if (!online()) { <div class="offline">{{ t('offline') }}</div> }
      @if (flash()) { <div class="msg toast" role="status" [class.ok]="flash()!.ok" [class.bad]="!flash()!.ok">{{ flash()!.text }}</div> }

      @if (loading()) { <div class="card">{{ t('loading') }}</div> }
      @else if (loadError()) {
        <div class="card"><div class="msg bad">{{ loadError() }}</div><button class="btn" (click)="load()">{{ t('retry') }}</button></div>
      } @else {
      @if (g(); as o) {
        @if (detail()?.specialInstructions) {
          <div class="msg warn"><b>{{ t('instructions') }}:</b> {{ detail()!.specialInstructions }}</div>
        }

        @if (tracked()) {
          <!-- Stepper -->
          <div class="steps">
            @for (s of steps(); track s.key; let i = $index) {
              <div class="step" [class.done]="s.done"><span>{{ s.done ? '✓' : i + 1 }}</span>{{ t(s.key) }}</div>
            }
          </div>

          <!-- 1. Count -->
          @if (!released()) {
            <div class="card">
              <h2>{{ t('countTitle') }}</h2>
              @if (o.isAwaitingCount || o.lines.length === 0) {
                <div class="msg warn">{{ t('noItems') }}</div>
                <button class="btn" (click)="openBill()">{{ t('editBill') }}</button>
              } @else if (o.countCheckedAt && !recounting() && openDiffs().length === 0) {
                <div class="row between">
                  <div class="msg ok grow">✓ {{ t('countsOk') }}: {{ countSummary() }}</div>
                  <button class="btn ghost" (click)="startRecount()">{{ t('recount') }}</button>
                </div>
              } @else if (!o.countCheckedAt || recounting()) {
                <p class="hint">{{ t('countHint') }}</p>
                <div class="scroll"><table>
                  <thead><tr><th>{{ t('colItem') }}</th><th>{{ t('onBill') }}</th><th>{{ t('inBag') }}</th></tr></thead>
                  <tbody>
                    @for (l of o.lines; track l.orderItemId) {
                      <tr [class.diff]="recv(l.orderItemId, l.quantity) !== l.quantity">
                        <td><b>{{ l.label }}</b><div class="muted small">{{ l.route }}</div></td>
                        <td class="big">{{ l.quantity }}</td>
                        <td>
                          <div class="stepper">
                            <button type="button" (click)="bump(l.orderItemId, l.quantity, -1)">−</button>
                            <input type="number" min="0" [ngModel]="recv(l.orderItemId, l.quantity)" (ngModelChange)="setRecv(l.orderItemId, $event)" />
                            <button type="button" (click)="bump(l.orderItemId, l.quantity, 1)">+</button>
                          </div>
                        </td>
                      </tr>
                    }
                  </tbody>
                </table></div>
                <div class="row" style="margin-top:10px">
                  <input class="grow" [(ngModel)]="countNote" [placeholder]="t('notePh')" [attr.aria-label]="t('note')" />
                  <button class="btn big" [disabled]="busy()" (click)="confirmCounts()">{{ t('confirmCounts') }}</button>
                </div>
              }

              @for (d of openDiffs(); track d.id) {
                <div class="diffbox">
                  <b>{{ t('diffLine', { item: d.itemLabel, b: d.booked, r: d.received }) }}</b>
                  <div class="muted small">{{ t('diffInfo') }} @if (d.note) { · {{ d.note }} }</div>
                  @if (resolving() === d.id) {
                    <div class="row" style="margin-top:8px">
                      @for (r of resolutions; track r.v) {
                        <button type="button" class="btn ghost" [class.picked]="resKind === r.v" (click)="resKind = r.v">{{ t(r.k) }}</button>
                      }
                    </div>
                    <div class="row" style="margin-top:8px">
                      <input class="grow" [(ngModel)]="resNote" [placeholder]="t('resNote')" />
                      <button class="btn ghost" (click)="resolving.set(null)">{{ t('cancel') }}</button>
                      <button class="btn amber" [disabled]="!resNote.trim() || busy()" (click)="resolve(d)">{{ t('markResolved') }}</button>
                    </div>
                  } @else {
                    <div class="row" style="margin-top:8px">
                      <button class="btn ghost" [disabled]="o.summary.active > 0" (click)="openBill()">{{ t('editBill') }}</button>
                      <button class="btn amber" (click)="startResolve(d)">{{ t('resolve') }}</button>
                    </div>
                  }
                </div>
              }

              @if (billOpen()) {
                <div class="bill">
                  <h2>{{ t('billTitle') }}</h2>
                  <p class="hint">{{ t('billHint') }}</p>
                  @for (b of bill; track $index; let i = $index) {
                    <div class="row billrow">
                      <select class="grow" [(ngModel)]="b.serviceId" (ngModelChange)="b.garmentTypeId = null">
                        <option [ngValue]="''" disabled>{{ t('service') }}</option>
                        @for (s of catalog(); track s.id) { <option [ngValue]="s.id">{{ s.name }}</option> }
                      </select>
                      <select class="grow" [(ngModel)]="b.garmentTypeId">
                        <option [ngValue]="null">{{ t('garment') }} —</option>
                        @for (gt of garmentsFor(b.serviceId); track gt.id) { <option [ngValue]="gt.id">{{ gt.name }}</option> }
                      </select>
                      <input class="qty" type="number" min="1" [(ngModel)]="b.quantity" [attr.aria-label]="t('qty')" />
                      <button class="btn red" type="button" (click)="bill.splice(i, 1)">{{ t('remove') }}</button>
                    </div>
                  }
                  <div class="row" style="margin-top:8px">
                    <button class="btn ghost" (click)="bill.push({ serviceId: '', garmentTypeId: null, serviceTreatmentId: null, quantity: 1 })">+ {{ t('addLine') }}</button>
                    <span class="grow"></span>
                    <button class="btn ghost" (click)="billOpen.set(false)">{{ t('cancel') }}</button>
                    <button class="btn" [disabled]="!billValid() || busy()" (click)="saveBill()">{{ t('saveBill') }}</button>
                  </div>
                </div>
              }
            </div>
          }

          <!-- 2. Garments -->
          <div class="card">
            <div class="row between">
              <h2>{{ t('garmentsTitle') }} ({{ o.summary.active }})</h2>
              @if (active().length > 0) {
                <button class="btn" [disabled]="selected().length === 0" (click)="printing.set(selected())">🖨 {{ t('printSelected', { n: selected().length }) }}</button>
              }
            </div>
            @if (active().length === 0) {
              <p class="hint">{{ t('tagsHint', { n: o.summary.expected }) }}</p>
            }
            @if (missingTags() > 0) {
              <button class="btn big" [disabled]="!countOk() || busy()" (click)="generate()">{{ t('createTags', { n: missingTags() }) }}</button>
              @if (!countOk()) { <span class="muted"> {{ t('bNeedCount') }}</span> }
            }
            @if (active().length > 0) {
              <div class="scroll"><table>
                <thead><tr>
                  <th><input type="checkbox" class="cb" [checked]="allSelected()" (change)="toggleAll()" [attr.aria-label]="t('selectAll')" /></th>
                  <th>{{ t('colTag') }}</th><th>{{ t('colItem') }}</th><th>{{ t('colColour') }}</th><th>{{ t('colNotes') }}</th><th>{{ t('colStatus') }}</th><th></th>
                </tr></thead>
                <tbody>
                  @for (p of active(); track p.id) {
                    <tr [class.sub]="p.parentPieceId">
                      <td><input type="checkbox" class="cb" [checked]="sel().has(p.id)" (change)="toggle(p.id)" /></td>
                      <td><b class="code">{{ p.pieceCode }}</b></td>
                      <td>@if (p.parentPieceId) { ↳ {{ t('partOf') }}: } {{ p.componentLabel || p.description || p.garmentTypeName || p.serviceName }}<div class="muted small">{{ p.routeLabel }}</div></td>
                      <td>{{ p.colour || '—' }}</td>
                      <td class="notes">{{ p.conditionNotes || p.careNotes || '' }} @if (p.photoUrls.length) { 📷{{ p.photoUrls.length }} }</td>
                      <td><span class="chip {{ chip(p).cls }}">{{ chip(p).text }}</span></td>
                      <td><button class="btn ghost sm" (click)="editing() === p.id ? editing.set(null) : startEdit(p)">{{ t('edit') }}</button></td>
                    </tr>
                    @if (editing() === p.id) {
                      <tr class="editrow"><td colspan="7">
                        <div class="editgrid">
                          <label>{{ t('description') }}<input [(ngModel)]="form.description" /></label>
                          <label>{{ t('colour') }}<input [(ngModel)]="form.colour" list="fd-colours" /></label>
                          <label>{{ t('care') }}<input [(ngModel)]="form.careNotes" [placeholder]="t('carePh')" /></label>
                          <label>{{ t('condition') }}<input [(ngModel)]="form.conditionNotes" [placeholder]="t('conditionPh')" /></label>
                        </div>
                        <datalist id="fd-colours">@for (c of colours; track c) { <option [value]="c"></option> }</datalist>
                        <div class="row" style="margin-top:10px">
                          <button class="btn" [disabled]="busy()" (click)="savePiece(p)">{{ t('save') }}</button>
                          <label class="btn ghost filebtn">📷 {{ t('photo') }}<input type="file" accept="image/*" capture="environment" (change)="photo(p, $event)" hidden /></label>

                          @if (p.tagStatus !== 'NotPrinted') { <button class="btn ghost" (click)="printing.set([p])">🖨 {{ t('reprint') }}</button> }
                          <a class="btn ghost" [routerLink]="['/facility/garment', p.id]">{{ t('history') }}</a>
                          <span class="grow"></span>
                        </div>
                        @if (p.stage === 'Registered') {
                          <div class="row" style="margin-top:10px">
                            @if (!p.parentPieceId) {
                              <input class="grow" [(ngModel)]="partName" [placeholder]="t('partPrompt')" />
                              <button class="btn ghost" [disabled]="!partName.trim() || busy()" (click)="addPart(p)">+ {{ t('addPart') }}</button>
                            }
                          </div>
                          <div class="row" style="margin-top:8px">
                            <input class="grow" [(ngModel)]="voidReason" [placeholder]="t('voidPrompt')" />
                            <button class="btn red" [disabled]="!voidReason.trim() || busy()" (click)="voidPiece(p)">{{ t('voidTag') }}</button>
                          </div>
                        }
                      </td></tr>
                    }
                  }
                </tbody>
              </table></div>
            }
          </div>

          <!-- 3. Scan -->
          @if (active().length > 0 && !released()) {
            <div class="card">
              <div class="row between">
                <h2>{{ t('scanTitle') }}</h2>
                <b>{{ t('scannedOf', { x: o.summary.verified, n: o.summary.active }) }}</b>
              </div>
              <div class="bar"><div [style.width.%]="o.summary.active ? (o.summary.verified * 100) / o.summary.active : 0"></div></div>
              <p class="hint">{{ t('scanHere') }}</p>
              <fd-scan-box #scanBox [busy]="scanBusy()" [placeholder]="t('scanHere')" (code)="verify($event)" />
              @for (f of feed(); track f.at) {
                <div class="msg" [class.ok]="f.ok" [class.bad]="!f.ok">{{ f.text }}</div>
              }
              @if (o.summary.active > 0 && o.summary.verified === o.summary.active) { <div class="msg ok">✓ {{ t('allScanned') }}</div> }
            </div>

            <!-- 4. Release -->
            <div class="card">
              <h2>{{ t('releaseTitle') }}</h2>
              @for (b of blockers(); track b) { <div class="blk">• {{ b }}</div> }
              <button class="btn green big" style="margin-top:10px" [disabled]="blockers().length > 0 || busy()" (click)="release()">
                {{ t('releaseBtn', { n: o.summary.active }) }}
              </button>
            </div>
          }
        } @else {
          <!-- Not using garment tags for this order -->
          <div class="card">
            <div class="msg warn">{{ o.mode === 'off' ? t('pilotOff') : t('notPilot') }} @if (o.cannotEnrolReason && o.mode !== 'off') { <small>{{ o.cannotEnrolReason }}</small> }</div>
            @if (detail(); as d) {
              <table><tbody>
                @for (it of d.items; track $index) { <tr><td>{{ it.garmentTypeName || it.serviceName }}</td><td class="muted">{{ it.serviceName }}</td><td class="big">× {{ it.quantity }}</td></tr> }
              </tbody></table>
              @if (d.status === 'PickedUp') {
                @if (d.isAwaitingCount || d.items.length === 0) {
                  <div class="msg warn">{{ t('noItems') }}</div><button class="btn" (click)="openBill()">{{ t('editBill') }}</button>
                } @else {
                  <button class="btn big green" style="margin-top:12px" [disabled]="busy()" (click)="acceptIntake()">{{ t('acceptIntake') }}</button>
                }
              }
            }
          </div>
        }

        <!-- Cleaning stage -->
        @if (detail(); as d) {
          @if (stageIndex(d.status) >= 0) {
            <div class="card">
              <h2>{{ t('stageTitle') }}</h2>
              <div class="stagebar">
                @for (s of stages; track s; let i = $index) {
                  <div class="st" [class.done]="i <= stageIndex(d.status)">{{ i18n.stage(s) }}</div>
                }
              </div>
              @if (nextStage(d.status); as ns) {
                <button class="btn big" style="margin-top:12px" [disabled]="busy()" (click)="moveStage(ns)">{{ t('moveTo', { s: i18n.stage(ns) }) }}</button>
              }
            </div>
          }
        }
      }
      }
    </div>

    @if (printing().length > 0) {
      <fd-label-print [pieces]="printing()" (done)="printDone($event)" />
    }
  `,
  styles: [DESK_STYLES, `
    .back { color: #a9c6cc; text-decoration: none; font-weight: 700; display: inline-block; margin-bottom: 6px; }
    .between { justify-content: space-between; }
    .steps { display: flex; gap: 8px; flex-wrap: wrap; margin-bottom: 16px; }
    .step { background: rgba(255,255,255,.08); color: #d7ecef; border-radius: 999px; padding: 8px 14px 8px 8px; font-weight: 700; display: flex; align-items: center; gap: 8px; }
    .step span { width: 26px; height: 26px; border-radius: 50%; background: rgba(255,255,255,.2); display: grid; place-items: center; font-size: 13px; }
    .step.done { background: #0f7a52; color: #fff; } .step.done span { background: #fff; color: #0f7a52; }
    .big { font-size: 20px; font-weight: 800; }
    .small { font-size: 13px; }
    tr.diff td { background: #fff7ea; }
    .stepper { display: inline-flex; align-items: center; gap: 6px; }
    .stepper button { width: 46px; height: 46px; border-radius: 10px; border: 1px solid #c4d3d5; background: #fff; font-size: 22px; font-weight: 700; cursor: pointer; color: #044f60; }
    .stepper input { width: 70px; text-align: center; font-size: 20px; font-weight: 800; }
    .diffbox { background: #fff7ea; border: 1px solid #f0cf9c; border-radius: 12px; padding: 12px; margin-top: 12px; }
    .picked { background: #044f60 !important; color: #fff !important; }
    .bill { border-top: 1px solid #e6eded; margin-top: 14px; padding-top: 14px; }
    .billrow { margin-bottom: 8px; } .qty { width: 90px; }
    .cb { width: 22px; height: 22px; }
    .code { font-size: 16px; letter-spacing: .5px; }
    tr.sub td { background: #f7fafa; }
    .notes { max-width: 220px; font-size: 13.5px; }
    .sm { min-height: 38px; padding: 7px 12px; font-size: 14px; }
    .editrow td { background: #f3f8f8; }
    .editgrid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px; }
    @media (max-width: 700px) { .editgrid { grid-template-columns: minmax(0, 1fr); } }
    label { display: flex; flex-direction: column; gap: 4px; font-size: 13px; color: #5a6d71; }
    .filebtn { display: inline-flex; flex-direction: row; align-items: center; color: #044f60; font-size: 15px; }
    .bar { height: 10px; background: #e6eded; border-radius: 99px; overflow: hidden; margin: 8px 0 12px; }
    .bar div { height: 100%; background: #0f7a52; transition: width .3s; }
    .blk { color: #7a4800; font-weight: 600; margin: 4px 0; }
    .stagebar { display: flex; gap: 6px; flex-wrap: wrap; }
    .st { padding: 10px 16px; border-radius: 10px; background: #eef2f3; color: #5a6d71; font-weight: 700; }
    .st.done { background: #044f60; color: #fff; }
  `],
})
export class FacilityOrderComponent implements OnInit {
  i18n = inject(FacilityI18n);
  private api = inject(FacilityService);
  private route = inject(ActivatedRoute);
  private router = inject(Router);
  t = (k: string, v?: Record<string, string | number>) => this.i18n.t(k, v);
  @ViewChild('scanBox') scanBox?: FacilityScanBox;

  id = '';
  online = onlineSignal();
  g = signal<GarmentOrder | null>(null);
  detail = signal<FacilityOrderDetail | null>(null);
  catalog = signal<CatalogService[]>([]);
  loading = signal(true);
  loadError = signal('');
  busy = signal(false);
  flash = signal<{ ok: boolean; text: string } | null>(null);

  received: Record<string, number> = {};
  countNote = '';
  recounting = signal(false);
  resolving = signal<string | null>(null);
  resKind = 'other';
  resNote = '';
  resolutions = [{ v: 'bill_updated', k: 'resBill' }, { v: 'set_aside', k: 'resAside' }, { v: 'other', k: 'resOther' }];
  billOpen = signal(false);
  bill: BillLine[] = [];
  sel = signal(new Set<string>());
  editing = signal<string | null>(null);
  form: { description: string; colour: string; careNotes: string; conditionNotes: string } = { description: '', colour: '', careNotes: '', conditionNotes: '' };
  colours = ['White', 'Black', 'Blue', 'Navy', 'Grey', 'Red', 'Green', 'Yellow', 'Pink', 'Brown', 'Beige', 'Printed', 'Checks', 'Multi'];
  printing = signal<Piece[]>([]);
  scanBusy = signal(false);
  feed = signal<Feed[]>([]);
  private scanKeys = new Map<string, string>();
  stages = STAGES;

  tracked = computed(() => {
    const o = this.g();
    return !!o && (o.enrolled || (o.mode !== 'off' && o.canEnrol));
  });
  active = computed(() => (this.g()?.pieces ?? []).filter((p) => !p.isVoided));
  released = computed(() => this.active().length > 0 && this.active().every((p) => p.stage !== 'Registered'));
  openDiffs = computed(() => (this.g()?.discrepancies ?? []).filter((d) => !d.isResolved));
  countOk = computed(() => !!this.g()?.countCheckedAt && this.openDiffs().length === 0 && !this.recounting());
  missingTags = computed(() => (this.g()?.lines ?? []).reduce((s, l) => s + Math.max(0, l.quantity - l.activePieces), 0));
  selected = computed(() => this.active().filter((p) => this.sel().has(p.id)));
  allSelected = computed(() => this.active().length > 0 && this.active().every((p) => this.sel().has(p.id)));
  steps = computed(() => {
    const a = this.active();
    return [
      { key: 'stepCount', done: this.countOk() || this.released() },
      { key: 'stepTags', done: a.length > 0 && this.missingTags() === 0 },
      { key: 'stepPrint', done: a.length > 0 && a.every((p) => p.tagStatus !== 'NotPrinted') },
      { key: 'stepScan', done: a.length > 0 && a.every((p) => p.tagStatus === 'Verified') },
      { key: 'stepRelease', done: this.released() },
    ];
  });
  /** Same rules as the server, worded for staff in their language. */
  blockers = computed(() => {
    const o = this.g();
    if (!o) return [];
    const b: string[] = [];
    if (!o.enrolled || this.active().length === 0) return [this.t('bNeedTags')];
    if (!o.countCheckedAt) b.push(this.t('bNeedCount'));
    if (this.openDiffs().length) b.push(this.t('bOpenDiff', { n: this.openDiffs().length }));
    for (const l of o.lines) if (l.activePieces !== l.quantity) b.push(this.t('bLine', { item: l.label, a: l.activePieces, q: l.quantity }));
    const unscanned = this.active().filter((p) => p.stage === 'Registered' && p.tagStatus !== 'Verified').length;
    if (unscanned) b.push(this.t('bUnscanned', { n: unscanned }));
    const held = this.active().filter((p) => p.isOnHold).length;
    if (held) b.push(this.t('bHold', { n: held }));
    return b;
  });

  ngOnInit() {
    this.id = this.route.snapshot.paramMap.get('id') ?? '';
    this.load();
  }

  load() {
    this.loading.set(true);
    this.loadError.set('');
    forkJoin({ g: this.api.garments(this.id), d: this.api.orderDetail(this.id) }).subscribe({
      next: ({ g, d }) => { this.g.set(g); this.detail.set(d); this.loading.set(false); },
      error: (e) => { this.loadError.set(`${this.t('errGeneric')} ${apiError(e, '')}`); this.loading.set(false); },
    });
  }

  private refresh(after?: () => void) {
    forkJoin({ g: this.api.garments(this.id), d: this.api.orderDetail(this.id) }).subscribe({
      next: ({ g, d }) => { this.g.set(g); this.detail.set(d); after?.(); },
    });
  }

  /** Runs a server action; shows a translated message either way. */
  private run<T>(obs: import('rxjs').Observable<T>, okKey: string | null, then?: (v: T) => void) {
    if (!this.online()) { this.say(false, this.t('offline')); return; }
    this.busy.set(true);
    obs.subscribe({
      next: (v) => { this.busy.set(false); if (okKey) this.say(true, this.t(okKey)); then?.(v); this.refresh(); },
      error: (e) => { this.busy.set(false); this.say(false, `${this.t('errGeneric')} ${apiError(e, '')}`); this.refresh(); },
    });
  }

  private say(ok: boolean, text: string) {
    this.flash.set({ ok, text });
    setTimeout(() => { if (this.flash()?.text === text) this.flash.set(null); }, 6000);
  }

  chip(p: Piece) {
    const l = tagLabel(p);
    const map: Record<string, string> = {
      'Not printed': 'tNotPrinted', 'Printed · scan it': 'tPrinted', Scanned: 'tScanned', 'In processing': 'tInCleaning',
      'Rescan tag': 'tRescan', Voided: 'tVoided', 'On hold': 'tHold',
    };
    return { text: this.t(map[l.text] ?? l.text), cls: l.cls };
  }

  countSummary() {
    return (this.g()?.lines ?? []).map((l) => `${l.quantity} × ${l.label}`).join(', ');
  }

  // ── Count ──
  recv(id: string, q: number) { return this.received[id] ?? q; }
  setRecv(id: string, v: number) { this.received[id] = Math.max(0, Math.floor(Number(v) || 0)); }
  bump(id: string, q: number, d: number) { this.setRecv(id, this.recv(id, q) + d); }
  startRecount() { this.received = {}; this.recounting.set(true); }

  confirmCounts() {
    const o = this.g()!;
    const counts: Record<string, number> = {};
    for (const l of o.lines) counts[l.orderItemId] = this.recv(l.orderItemId, l.quantity);
    this.run(this.api.recordCount(this.id, counts, this.countNote), null, (r) => {
      this.recounting.set(false);
      this.received = {};
      this.countNote = '';
      const open = r.discrepancies.filter((d) => !d.isResolved).length;
      this.say(open === 0, open === 0 ? this.t('countsOk') : this.t('bOpenDiff', { n: open }) + ' ' + this.t('diffInfo'));
    });
  }

  startResolve(d: Discrepancy) { this.resolving.set(d.id); this.resKind = 'other'; this.resNote = ''; }
  resolve(d: Discrepancy) {
    this.run(this.api.resolveDiscrepancy(d.id, this.resKind, this.resNote.trim()), 'saved', () => this.resolving.set(null));
  }

  // ── Bill ──
  openBill() {
    const o = this.g();
    this.bill = (o?.lines ?? []).map((l) => ({ serviceId: l.serviceId, garmentTypeId: l.garmentTypeId, serviceTreatmentId: l.serviceTreatmentId, quantity: l.quantity }));
    if (this.bill.length === 0) this.bill.push({ serviceId: '', garmentTypeId: null, serviceTreatmentId: null, quantity: 1 });
    if (this.catalog().length === 0) this.api.catalog().subscribe((c) => this.catalog.set(c));
    this.billOpen.set(true);
  }
  garmentsFor(serviceId: string) { return this.catalog().find((s) => s.id === serviceId)?.garmentTypes ?? []; }
  billValid() { return this.bill.length > 0 && this.bill.every((b) => b.serviceId && b.quantity >= 1); }
  saveBill() {
    this.run(this.api.updateBill(this.id, this.bill), 'billSaved', () => { this.billOpen.set(false); this.recounting.set(true); this.received = {}; });
  }

  // ── Tags ──
  generate() { this.run(this.api.generate(this.id), 'tagsCreated', (r) => this.sel.set(new Set(r.pieces.filter((p) => !p.isVoided && p.tagStatus === 'NotPrinted').map((p) => p.id)))); }
  toggle(id: string) { const s = new Set(this.sel()); s.has(id) ? s.delete(id) : s.add(id); this.sel.set(s); }
  toggleAll() { this.sel.set(this.allSelected() ? new Set() : new Set(this.active().map((p) => p.id))); }

  startEdit(p: Piece) {
    this.form = { description: p.description ?? '', colour: p.colour ?? '', careNotes: p.careNotes ?? '', conditionNotes: p.conditionNotes ?? '' };
    this.editing.set(p.id);
  }
  savePiece(p: Piece) { this.run(this.api.updatePiece(p.id, this.form), 'saved', () => this.editing.set(null)); }
  photo(p: Piece, ev: Event) {
    const f = (ev.target as HTMLInputElement).files?.[0];
    if (f) this.run(this.api.addPhoto(p.id, f), 'photoSaved');
  }
  partName = '';
  voidReason = '';
  addPart(p: Piece) {
    const label = this.partName.trim();
    if (label) this.run(this.api.addComponent(p.id, label), 'saved', () => (this.partName = ''));
  }
  voidPiece(p: Piece) {
    const reason = this.voidReason.trim();
    if (reason) this.run(this.api.voidPiece(p.id, reason), 'saved', () => { this.voidReason = ''; this.editing.set(null); });
  }

  printDone(ok: boolean) {
    const had = this.printing().length > 0;
    this.printing.set([]);
    if (had) this.refresh(() => {
      if (ok) { this.say(true, this.t('printSaved')); this.sel.set(new Set()); setTimeout(() => this.scanBox?.focus(), 100); }
    });
  }

  // ── Scan ──
  private queue: string[] = [];
  /** Scans are checked one at a time, in the order they were scanned. */
  verify(code: string) {
    if (this.scanBusy()) { this.queue.push(code); return; }
    this.verifyNow(code);
  }
  private next() {
    const c = this.queue.shift();
    if (c) this.verifyNow(c);
  }
  private verifyNow(code: string) {
    if (!this.online()) { this.push(false, this.t('offline')); this.queue = []; return; }
    const key = this.scanKeys.get(code) ?? newIdempotencyKey();
    this.scanKeys.set(code, key);
    this.scanBusy.set(true);
    this.api.verifyTag(this.id, code, key).subscribe({
      next: (r) => {
        this.scanBusy.set(false);
        this.scanKeys.delete(code);
        const c = r.piece?.pieceCode ?? code;
        const other = r.message.match(/#(\S+?)\.?$/)?.[1] ?? '';
        const text = {
          verified: this.t('oVerified', { code: c }), already: this.t('oAlready', { code: c }),
          wrong_order: this.t('oWrongOrder', { other: other ? '#' + other : '' }), not_found: this.t('oNotFound'),
          voided: this.t('oVoided'), invalid: this.t('oInvalid'), not_a_tag: this.t('oNotATag'),
        }[r.outcome];
        const ok = r.outcome === 'verified' || r.outcome === 'already';
        this.push(ok, text);
        this.beep(ok);
        if (r.order) this.g.set(r.order);
        this.next();
      },
      error: (e) => { this.scanBusy.set(false); this.push(false, `${this.t('errGeneric')} ${apiError(e, '')}`); this.beep(false); this.next(); },
    });
  }
  private push(ok: boolean, text: string) { this.feed.set([{ ok, text, at: new Date() }, ...this.feed()].slice(0, 4)); }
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

  // ── Release / intake / stages ──
  release() { this.run(this.api.release(this.id), 'released'); }
  acceptIntake() { this.run(this.api.acceptIntake(this.id), 'intakeAccepted'); }
  stageIndex(status: string) { return STAGES.indexOf(status === 'ReadyForDelivery' ? 'Ready' : status); }
  nextStage(status: string) { const i = this.stageIndex(status); return i >= 0 && i < STAGES.length - 1 ? STAGES[i + 1] : null; }
  moveStage(s: string) { this.run(this.api.setStage(this.id, s), null, () => this.say(true, this.t('stageMoved', { s: this.i18n.stage(s) }))); }
}
