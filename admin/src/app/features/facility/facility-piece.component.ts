import { Component, OnInit, inject, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { FacilityI18n } from './facility-i18n';
import { FacilityService, Piece, PieceDetail, apiError, tagLabel } from './facility.service';
import { DESK_STYLES, FacilityLabelPrint, FacilityLangSwitch } from './facility-shared';

/** What a scan opens: where the garment is, who handled it last, its history. */
@Component({
  selector: 'app-facility-piece',
  standalone: true,
  imports: [CommonModule, RouterLink, FacilityLangSwitch, FacilityLabelPrint],
  template: `
    <div class="page">
      <div class="head">
        <div>
          <a class="back" routerLink="/facility">← {{ t('backToDesk') }}</a>
          <h1>{{ d()?.piece?.pieceCode || '' }}</h1>
        </div>
        <fd-lang />
      </div>
      @if (error()) { <div class="card"><div class="msg bad">{{ error() }}</div><button class="btn" (click)="load()">{{ t('retry') }}</button></div> }
      @if (d(); as x) {
        <div class="cols">
          <div class="card">
            <div class="row between">
              <h2>{{ x.piece.componentLabel || x.piece.description || x.piece.garmentTypeName || x.piece.serviceName }}</h2>
              <span class="chip {{ chip(x.piece).cls }}">{{ chip(x.piece).text }}</span>
            </div>
            <a class="link" [routerLink]="['/facility', x.piece.orderId]">#{{ x.piece.orderNumber }} →</a>
            <table class="kv"><tbody>
              <tr><th>{{ t('route') }}</th><td>{{ x.piece.routeLabel }}</td></tr>
              <tr><th>{{ t('stage') }}</th><td>{{ stage(x.piece.stage) }}</td></tr>
              <tr><th>{{ t('location') }}</th><td>{{ i18n.location(x.piece.location) || '—' }}</td></tr>
              <tr><th>{{ t('lastHandled') }}</th><td>{{ x.piece.lastActorName || '—' }} · {{ x.piece.lastEventAt | date: 'd MMM, h:mm a' }}</td></tr>
              <tr><th>{{ t('colour') }}</th><td>{{ x.piece.colour || '—' }}</td></tr>
              <tr><th>{{ t('care') }}</th><td>{{ x.piece.careNotes || '—' }}</td></tr>
              <tr><th>{{ t('condition') }}</th><td>{{ x.piece.conditionNotes || '—' }}</td></tr>
              @if (x.piece.isOnHold) { <tr><th>{{ t('onHold') }}</th><td>{{ x.piece.holdReason }}</td></tr> }
              @if (!x.piece.isVoided) { <tr><th>{{ t('nextStep') }}</th><td>{{ nextSteps(x.piece) }}</td></tr> }
            </tbody></table>
            @if (x.piece.photoUrls.length) {
              <div class="photos">@for (u of x.piece.photoUrls; track u) { <a [href]="u" target="_blank"><img [src]="u" alt="" /></a> }</div>
            }
            @if (x.components.length) {
              <h2 style="margin-top:14px">{{ t('parts') }}</h2>
              @for (c of x.components; track c.id) {
                <a class="link part" [routerLink]="['/facility/garment', c.id]">{{ c.pieceCode }} · {{ c.componentLabel }}</a>
              }
            }
            @if (x.piece.tagStatus !== 'NotPrinted' && !x.piece.isVoided) {
              <button class="btn ghost" style="margin-top:14px" (click)="printing.set([x.piece])">🖨 {{ t('reprint') }}</button>
            }
          </div>
          <div class="card">
            <h2>{{ t('history') }}</h2>
            @for (e of x.events; track e.id) {
              <div class="ev">
                <b>{{ i18n.event(e.type) }}</b>
                <div class="muted small">{{ e.createdAt | date: 'd MMM, h:mm a' }} · {{ e.actorName || '—' }} @if (e.location) { · {{ i18n.location(e.location) }} }</div>
                @if (e.reason) { <div class="small">{{ t('reason') }}: {{ e.reason }}</div> }
              </div>
            }
          </div>
        </div>
      }
    </div>
    @if (printing().length) { <fd-label-print [pieces]="printing()" (done)="printing.set([]); load()" /> }
  `,
  styles: [DESK_STYLES, `
    .back { color: #a9c6cc; text-decoration: none; font-weight: 700; display: inline-block; margin-bottom: 6px; }
    .between { justify-content: space-between; }
    .cols { display: grid; grid-template-columns: minmax(0, 3fr) minmax(0, 2fr); gap: 16px; align-items: start; }
    @media (max-width: 900px) { .cols { grid-template-columns: minmax(0, 1fr); } }
    .kv th { width: 40%; } .small { font-size: 13px; }
    .photos { display: flex; gap: 8px; flex-wrap: wrap; margin-top: 10px; }
    .photos img { width: 96px; height: 96px; object-fit: cover; border-radius: 10px; }
    .part { display: block; margin: 4px 0; }
    .ev { border-left: 3px solid #044f60; padding: 4px 0 10px 12px; margin-bottom: 4px; }
  `],
})
export class FacilityPieceComponent implements OnInit {
  i18n = inject(FacilityI18n);
  private api = inject(FacilityService);
  private route = inject(ActivatedRoute);
  t = (k: string, v?: Record<string, string | number>) => this.i18n.t(k, v);
  d = signal<PieceDetail | null>(null);
  error = signal('');
  printing = signal<Piece[]>([]);
  private id = '';

  ngOnInit() {
    this.route.paramMap.subscribe((p) => { this.id = p.get('id') ?? ''; this.load(); });
  }

  load() {
    this.error.set('');
    this.api.piece(this.id).subscribe({
      next: (d) => this.d.set(d),
      error: (e) => this.error.set(`${this.t('errGeneric')} ${apiError(e, '')}`),
    });
  }

  stage(s: string) {
    return this.i18n.stage(s) || s;
  }
  nextSteps(p: Piece) {
    return p.nextSteps.length ? p.nextSteps.map((s) => this.stage(s)).join(' / ') : '—';
  }
  chip(p: Piece) {
    const l = tagLabel(p);
    const map: Record<string, string> = {
      'Not printed': 'tNotPrinted', 'Printed · scan it': 'tPrinted', Scanned: 'tScanned', 'In processing': 'tInCleaning',
      'Rescan tag': 'tRescan', Voided: 'tVoided', 'On hold': 'tHold',
    };
    return { text: this.t(map[l.text] ?? l.text), cls: l.cls };
  }
}
