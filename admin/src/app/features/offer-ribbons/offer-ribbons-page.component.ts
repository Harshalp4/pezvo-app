import { Component, OnInit } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { PermissionsService } from '../../core/permissions.service';
import { PromoCode } from '../coupons/coupons.service';
import { formatIst, istLocalToUtcIso, utcIsoToIstLocal } from '../banners/banners-page.component';
import {
  OfferRibbonAdminDto,
  OfferRibbonOptions,
  OfferRibbonsService,
  RibbonActionType,
  RibbonAudience,
  RibbonHomeStyle,
  RibbonRouteOption,
  RibbonScreen,
  RibbonServiceOption,
  RibbonStyle,
  SaveOfferRibbonRequest,
} from './offer-ribbons.service';

/** Screens covered by the "All screens" shortcut (order_card is opt-in on its own). */
const MAIN_SCREENS: RibbonScreen[] = ['home', 'services', 'summary', 'orders', 'profile', 'rewards'];

const SCREEN_LABELS: Record<RibbonScreen, string> = {
  home: 'Home',
  services: 'Services',
  summary: 'Order summary',
  orders: 'Orders / tracking',
  order_card: 'Order-tracking card (next order)',
  profile: 'Profile',
  rewards: 'Rewards',
};

/** Same palette the customer app uses (see spec "Colours"). */
const STYLE_COLORS: Record<RibbonStyle, { bg: string; fg: string; accent: string; label: string }> = {
  gold: { bg: '#D4A35B', fg: '#30200B', accent: '#30200B', label: 'Gold' },
  teal: { bg: '#044F60', fg: '#FFFFFF', accent: '#F2D9B0', label: 'Teal' },
  cream: { bg: '#F5EBDC', fg: '#5A3F17', accent: '#5A3F17', label: 'Cream' },
};

type PreviewScreen = 'home' | 'services' | 'summary';

interface RibbonForm {
  text: string;
  promoCodeId: string;
  actionType: RibbonActionType;
  actionRoute: string;
  actionUrl: string;
  homeStyle: RibbonHomeStyle;
  ticketTitle: string;
  ticketSubtitle: string;
  showSideTab: boolean;
  cornerLabel: string;
  cornerAllServices: boolean;
  cornerServiceIds: string[];
  cornerOnBookCard: boolean;
  cornerOnRewardsCard: boolean;
  screens: RibbonScreen[];
  startLocal: string;
  endLocal: string;
  audience: RibbonAudience;
  showCountdown: boolean;
  dismissible: boolean;
  style: RibbonStyle;
  displayOrder: number;
}

@Component({
  selector: 'app-offer-ribbons-page',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="page">
      <div class="page-head">
        <div>
          <h1>Offer ribbons</h1>
          <p class="sub">
            Text offers shown across the customer app: top ribbon or Home ticket, side OFFERS tab,
            corner sashes and the order-tracking card. Times are shown and entered in IST.
          </p>
        </div>
        <button class="primary" *ngIf="canManage && !editorOpen" (click)="openCreate()">
          + New ribbon
        </button>
      </div>

      <!-- ── Editor ──────────────────────────────────────────────────────── -->
      <div class="card editor" *ngIf="editorOpen" id="ribbon-editor">
        <div class="card-head">
          <h2>{{ editing ? 'Edit ribbon' : 'New ribbon' }}</h2>
          <button class="link" (click)="closeEditor()">Close</button>
        </div>

        <div class="layout">
          <div class="form-col">
            <!-- 1. Offer -->
            <section class="sec">
              <h3><span class="num">1</span> Offer</h3>
              <label class="block">
                Ribbon text
                <input
                  [(ngModel)]="form.text"
                  maxlength="90"
                  placeholder="{discount} off your first order, up to {cap}"
                />
                <span class="hint">{{ form.text.length }}/90 · {{ placeholderHint }}</span>
              </label>
              <div class="grid2">
                <label>
                  Coupon
                  <select [(ngModel)]="form.promoCodeId">
                    <option value="">— no coupon —</option>
                    <option *ngFor="let p of promos" [ngValue]="p.id">
                      {{ p.code }} · {{ promoSummary(p) }}{{ promoLive(p) ? '' : ' (not live)' }}
                    </option>
                  </select>
                  <span class="warn" *ngIf="promosErr">{{ promosErr }}</span>
                  <span class="warn" *ngIf="selectedPromo && !promoLive(selectedPromo)">
                    This coupon is not live; the app hides its code until it is.
                  </span>
                </label>
                <label>
                  On tap
                  <select [(ngModel)]="form.actionType">
                    <option value="apply_code">Apply the coupon</option>
                    <option value="route">Open an app screen</option>
                    <option value="url">Open a website link</option>
                    <option value="none">Nothing</option>
                  </select>
                </label>
              </div>
              <div class="grid2" *ngIf="form.actionType === 'route' || form.actionType === 'url'">
                <label *ngIf="form.actionType === 'route'">
                  App screen
                  <select [(ngModel)]="form.actionRoute">
                    <option value="">— choose a screen —</option>
                    <option *ngFor="let r of routes" [ngValue]="r.value">{{ r.label }}</option>
                  </select>
                </label>
                <label *ngIf="form.actionType === 'url'">
                  Website link (https)
                  <input [(ngModel)]="form.actionUrl" maxlength="300" placeholder="https://pezvo.com/offers" />
                </label>
              </div>
            </section>

            <!-- 2. Placement -->
            <section class="sec">
              <h3><span class="num">2</span> Placement</h3>
              <label class="block">
                Home style
                <div class="seg">
                  <button type="button" [class.on]="form.homeStyle === 'ribbon'" (click)="form.homeStyle = 'ribbon'">
                    Slim ribbon
                  </button>
                  <button type="button" [class.on]="form.homeStyle === 'ticket'" (click)="form.homeStyle = 'ticket'">
                    Gold ticket
                  </button>
                </div>
              </label>
              <div class="grid2" *ngIf="form.homeStyle === 'ticket'">
                <label>
                  Ticket title
                  <input [(ngModel)]="form.ticketTitle" maxlength="30" placeholder="{discount} OFF" />
                </label>
                <label>
                  Ticket subtitle
                  <input
                    [(ngModel)]="form.ticketSubtitle"
                    maxlength="70"
                    placeholder="First order · up to {cap} · till 31 Dec"
                  />
                </label>
              </div>
              <label class="check block">
                <input type="checkbox" [(ngModel)]="form.showSideTab" />
                List in the side OFFERS tab on Home
              </label>
              <div class="grid2">
                <label>
                  Corner sash label (optional)
                  <input [(ngModel)]="form.cornerLabel" maxlength="14" placeholder="SAVE {discount}" />
                  <span class="hint">Leave empty for no sashes.</span>
                </label>
                <div class="checks-col" [class.dim]="!form.cornerLabel.trim()">
                  <label class="check">
                    <input type="checkbox" [(ngModel)]="form.cornerOnBookCard" />
                    Sash on the Home "book a pickup" card
                  </label>
                  <label class="check">
                    <input type="checkbox" [(ngModel)]="form.cornerOnRewardsCard" />
                    Sash on the coins / wallet card
                  </label>
                </div>
              </div>
              <div class="block" [class.dim]="!form.cornerLabel.trim()">
                <div class="lbl">Sash on service cards</div>
                <div class="chips">
                  <button
                    type="button"
                    class="chip"
                    [class.on]="form.cornerAllServices"
                    (click)="toggleAllServices()"
                  >
                    All services
                  </button>
                  <button
                    type="button"
                    class="chip"
                    *ngFor="let s of services"
                    [class.on]="!form.cornerAllServices && form.cornerServiceIds.includes(s.id)"
                    [disabled]="form.cornerAllServices"
                    (click)="toggleService(s.id)"
                  >
                    {{ s.emoji ? s.emoji + ' ' : '' }}{{ s.name }}
                  </button>
                </div>
                <span class="warn" *ngIf="servicesErr">{{ servicesErr }}</span>
              </div>
            </section>

            <!-- 3. Screens -->
            <section class="sec">
              <h3><span class="num">3</span> Screens</h3>
              <label class="check block">
                <input type="checkbox" [ngModel]="allMainScreens" (ngModelChange)="setAllMainScreens($event)" />
                <strong>All screens</strong>
              </label>
              <div class="screens">
                <label class="check" *ngFor="let s of mainScreens">
                  <input type="checkbox" [ngModel]="hasScreen(s)" (ngModelChange)="toggleScreen(s, $event)" />
                  {{ screenLabel(s) }}
                </label>
              </div>
              <label class="check block" style="margin-top:10px">
                <input
                  type="checkbox"
                  [ngModel]="hasScreen('order_card')"
                  (ngModelChange)="toggleScreen('order_card', $event)"
                />
                {{ screenLabel('order_card') }}
              </label>
              <span class="hint">Order tracking only shows ribbons explicitly placed on Orders or the tracking card.</span>
            </section>

            <!-- 4. Schedule and audience -->
            <section class="sec">
              <h3><span class="num">4</span> Schedule and audience</h3>
              <div class="grid3">
                <label>
                  Starts (IST, optional)
                  <input type="datetime-local" [(ngModel)]="form.startLocal" />
                </label>
                <label>
                  Ends (IST, optional)
                  <input type="datetime-local" [(ngModel)]="form.endLocal" />
                </label>
                <label>
                  Display order
                  <input type="number" [(ngModel)]="form.displayOrder" min="0" />
                  <span class="hint">Lower shows first.</span>
                </label>
              </div>
              <div class="grid2">
                <label>
                  Audience
                  <select [(ngModel)]="form.audience">
                    <option value="everyone">Everyone</option>
                    <option value="new">New customers (no orders yet)</option>
                    <option value="returning">Returning customers</option>
                  </select>
                </label>
                <label>
                  Colour
                  <div class="seg">
                    <button
                      type="button"
                      *ngFor="let st of styleKeys"
                      [class.on]="form.style === st"
                      (click)="form.style = st"
                    >
                      <span class="swatch" [style.background]="styleColors[st].bg"></span>{{ styleColors[st].label }}
                    </button>
                  </div>
                </label>
              </div>
              <div class="checks-row">
                <label class="check">
                  <input type="checkbox" [(ngModel)]="form.showCountdown" />
                  Show countdown (last 7 days before the end)
                </label>
              </div>
            </section>

            <div class="actions">
              <button class="secondary" (click)="save(false)" [disabled]="saving">
                {{ saving ? 'Saving…' : 'Save as draft' }}
              </button>
              <button class="primary" (click)="save(true)" [disabled]="saving">
                {{ saving ? 'Saving…' : form.startLocal ? 'Schedule' : 'Publish' }}
              </button>
              <button class="link" (click)="closeEditor()">Cancel</button>
              <span class="ok" *ngIf="editorOk">{{ editorOk }}</span>
              <span class="err" *ngIf="editorErr">{{ editorErr }}</span>
            </div>

            <div class="sub-card" *ngIf="editing && auditLines.length">
              <button class="link" type="button" (click)="auditOpen = !auditOpen">
                {{ auditOpen ? '▾' : '▸' }} Audit log ({{ auditLines.length }})
              </button>
              <ul class="audit" *ngIf="auditOpen">
                <li *ngFor="let l of auditLines">{{ l }}</li>
              </ul>
            </div>
          </div>

          <!-- Preview column -->
          <div class="preview-col">
            <div class="card preview-card">
              <div class="card-head">
                <h2 style="margin:0">Preview</h2>
                <div class="seg small">
                  <button type="button" [class.on]="previewScreen === 'home'" (click)="previewScreen = 'home'">Home</button>
                  <button type="button" [class.on]="previewScreen === 'services'" (click)="previewScreen = 'services'">Services</button>
                  <button type="button" [class.on]="previewScreen === 'summary'" (click)="previewScreen = 'summary'">Summary</button>
                </div>
              </div>

              <div class="phone">
                <div class="phone-notch"></div>
                <div class="phone-screen">
                  <ng-container *ngIf="hasScreen(previewScreen); else notOnScreen">
                    <!-- Home ticket -->
                    <div
                      class="ticket"
                      *ngIf="previewScreen === 'home' && form.homeStyle === 'ticket'; else ribbonTpl"
                      [style.background]="colors.bg"
                      [style.color]="colors.fg"
                    >
                      <div class="t-main">
                        <div class="t-title">{{ fill(form.ticketTitle) || 'OFFER' }}</div>
                        <div class="t-sub">{{ fill(form.ticketSubtitle) || fill(form.text) || 'Ticket subtitle' }}</div>
                      </div>
                      <div class="t-stub" [style.borderColor]="colors.accent">
                        <span>{{ previewCode || 'CLAIM' }}</span>
                      </div>
                    </div>
                    <ng-template #ribbonTpl>
                      <div class="ribbon" [style.background]="colors.bg" [style.color]="colors.fg">
                        <span class="r-text">{{ fill(form.text) || 'Your offer text' }}</span>
                        <span class="r-code" *ngIf="previewCode" [style.borderColor]="colors.accent">{{ previewCode }}</span>
                        <span class="r-chip" *ngIf="countdownPreview" [style.borderColor]="colors.accent">{{ countdownPreview }}</span>
                      </div>
                    </ng-template>
                  </ng-container>
                  <ng-template #notOnScreen>
                    <p class="hint center">Not shown on this screen.</p>
                  </ng-template>

                  <!-- Home body -->
                  <ng-container *ngIf="previewScreen === 'home'">
                    <div class="book-card">
                      <span>Book a pickup</span>
                      <div class="sash big" *ngIf="sashOn && form.cornerOnBookCard" [style.background]="colors.bg" [style.color]="colors.fg">
                        {{ fill(form.cornerLabel) }}
                      </div>
                    </div>
                    <div class="tiles">
                      <div class="tile" *ngFor="let s of previewServices">
                        <span>{{ s.emoji || '🧺' }}</span>
                        <small>{{ s.name }}</small>
                        <div class="sash" *ngIf="sashOn && sashOnService(s.id)" [style.background]="colors.bg" [style.color]="colors.fg">
                          {{ fill(form.cornerLabel) }}
                        </div>
                      </div>
                    </div>
                    <div class="side-tab" *ngIf="form.showSideTab" [style.background]="colors.bg" [style.color]="colors.fg">
                      OFFERS
                    </div>
                  </ng-container>

                  <!-- Services body -->
                  <ng-container *ngIf="previewScreen === 'services'">
                    <div class="svc-row" *ngFor="let s of previewServices">
                      <span>{{ s.emoji || '🧺' }} {{ s.name }}</span>
                      <div class="sash" *ngIf="sashOn && sashOnService(s.id)" [style.background]="colors.bg" [style.color]="colors.fg">
                        {{ fill(form.cornerLabel) }}
                      </div>
                    </div>
                  </ng-container>

                  <!-- Summary body -->
                  <ng-container *ngIf="previewScreen === 'summary'">
                    <div class="phone-bar"><span></span><span class="short"></span></div>
                    <div class="unlock" *ngIf="selectedPromo && selectedPromo.minOrderAmount > 0">
                      Add ₹{{ selectedPromo.minOrderAmount }} more to use {{ selectedPromo.code }}
                      <div class="bar"><i [style.background]="colors.bg"></i></div>
                    </div>
                    <div class="coupon-box">
                      <span>Coupon</span><strong>{{ previewCode || '—' }}</strong>
                    </div>
                  </ng-container>
                </div>
              </div>
              <p class="hint" *ngIf="form.audience !== 'everyone'">
                Shown only to {{ form.audience === 'new' ? 'new' : 'returning' }} customers.
              </p>
            </div>
          </div>
        </div>
      </div>

      <!-- ── List ────────────────────────────────────────────────────────── -->
      <div class="card">
        <div class="card-head">
          <h2 style="margin:0">All ribbons</h2>
          <button class="link" (click)="load()" [disabled]="loading">Refresh</button>
        </div>
        <p class="err" *ngIf="listErr" style="margin-top:12px">{{ listErr }}</p>
        <p *ngIf="loading" style="margin-top:12px">Loading…</p>
        <table *ngIf="!loading && ribbons.length" class="tbl" style="margin-top:12px">
          <thead>
            <tr>
              <th>Status</th>
              <th>Text</th>
              <th>Code</th>
              <th>Screens</th>
              <th>Dates (IST)</th>
              <th *ngIf="canManage"></th>
            </tr>
          </thead>
          <tbody>
            <tr *ngFor="let r of ribbons">
              <td><span class="pill" [ngClass]="'st-' + r.status">{{ statusLabel(r.status) }}</span></td>
              <td>
                <div class="t-text">
                  <span class="dot" [style.background]="dotColor(r)"></span>{{ r.text }}
                </div>
                <div class="muted small" *ngIf="r.audience !== 'everyone'">{{ r.audience }} customers</div>
              </td>
              <td class="nowrap">{{ r.promoCode || '—' }}</td>
              <td>{{ screensOf(r) }}</td>
              <td class="nowrap">
                <span *ngIf="r.startsAt || r.endsAt">
                  {{ r.startsAt ? formatIst(r.startsAt) : 'Now' }} →
                  {{ r.endsAt ? formatIst(r.endsAt) : 'No end' }}
                </span>
                <span class="muted" *ngIf="!r.startsAt && !r.endsAt">Always</span>
              </td>
              <td class="row-actions" *ngIf="canManage">
                <ng-container *ngIf="confirmDeleteId !== r.id">
                  <button class="link" (click)="openEdit(r)">Edit</button>
                  <button class="link" (click)="togglePause(r)" [disabled]="busyId === r.id">
                    {{ r.isActive ? 'Pause' : 'Resume' }}
                  </button>
                  <button class="link danger" (click)="confirmDeleteId = r.id">Delete</button>
                </ng-container>
                <ng-container *ngIf="confirmDeleteId === r.id">
                  <span class="confirm">Are you sure?</span>
                  <button class="link danger" (click)="remove(r)" [disabled]="busyId === r.id">
                    {{ busyId === r.id ? 'Deleting…' : 'Delete' }}
                  </button>
                  <button class="link" (click)="confirmDeleteId = null">Cancel</button>
                </ng-container>
              </td>
            </tr>
          </tbody>
        </table>
        <p *ngIf="!loading && !ribbons.length && !listErr" class="muted" style="margin-top:12px">
          No offer ribbons yet.
        </p>
      </div>
    </div>
  `,
  styles: [
    `
      .page { padding: 24px; max-width: 1200px; }
      .page-head { display: flex; align-items: flex-start; justify-content: space-between; gap: 16px; }
      h1 { margin: 0 0 4px; font-size: 22px; }
      .sub { color: var(--text-muted); margin: 0 0 20px; }
      .card {
        background: #fff; color: #1f2937; border: 1px solid #e6e6e6; border-radius: 12px;
        padding: 20px; margin-bottom: 20px;
      }
      h2 { font-size: 15px; margin: 0 0 16px; }
      h3 { font-size: 13px; margin: 0 0 12px; color: #374151; display: flex; align-items: center; gap: 8px; }
      .num {
        width: 20px; height: 20px; border-radius: 50%; background: #044f60; color: #fff;
        font-size: 11px; display: inline-flex; align-items: center; justify-content: center;
      }
      .sec { border-bottom: 1px solid #eee; padding-bottom: 16px; margin-bottom: 16px; }
      .card-head { display: flex; align-items: center; justify-content: space-between; gap: 12px; }
      .layout { display: grid; grid-template-columns: 1fr 340px; gap: 20px; align-items: start; margin-top: 12px; }
      @media (max-width: 1000px) { .layout { grid-template-columns: 1fr; } }
      .grid2 { display: grid; grid-template-columns: 1fr 1fr; gap: 14px; margin-bottom: 14px; }
      .grid3 { display: grid; grid-template-columns: 1fr 1fr 1fr; gap: 14px; margin-bottom: 14px; }
      @media (max-width: 700px) { .grid2, .grid3 { grid-template-columns: 1fr; } }
      label { display: flex; flex-direction: column; font-size: 12px; color: #555; gap: 4px; }
      label.check { flex-direction: row; align-items: center; gap: 8px; font-size: 13px; color: #374151; }
      .lbl { font-size: 12px; color: #555; margin-bottom: 6px; }
      .block { margin-bottom: 14px; }
      .checks-col { display: flex; flex-direction: column; gap: 10px; justify-content: center; }
      .checks-row { display: flex; gap: 24px; flex-wrap: wrap; }
      .screens { display: grid; grid-template-columns: repeat(3, 1fr); gap: 8px; }
      @media (max-width: 700px) { .screens { grid-template-columns: 1fr 1fr; } }
      .dim { opacity: 0.5; }
      input, select {
        padding: 8px 10px; border: 1px solid #d4d4d4; border-radius: 8px; font-size: 14px;
        font-family: inherit; color: #1f2937; background: #fff;
      }
      input[type="checkbox"] { width: 16px; height: 16px; padding: 0; }
      .hint { font-size: 11px; color: #6b7280; }
      .center { text-align: center; }
      .warn { font-size: 12px; color: #b45309; }
      .ok { color: #1f6f43; font-size: 13px; }
      .err { color: #c0392b; font-size: 13px; }
      .muted { color: #6b7280; }
      .small { font-size: 11px; }
      .nowrap { white-space: nowrap; }
      .actions { margin-top: 8px; display: flex; align-items: center; gap: 12px; flex-wrap: wrap; }
      button.primary {
        background: #044f60; color: #fff; border: none; border-radius: 8px;
        padding: 10px 18px; font-weight: 600; cursor: pointer;
      }
      button.secondary {
        background: #f4f4f5; color: #1f2937; border: 1px solid #d4d4d4; border-radius: 8px;
        padding: 10px 18px; font-weight: 600; cursor: pointer;
      }
      button.primary:disabled, button.secondary:disabled { opacity: 0.6; cursor: default; }
      button.link { background: none; border: none; color: #044f60; cursor: pointer; font-weight: 600; padding: 0; }
      button.link:disabled { opacity: 0.5; cursor: default; }
      button.link.danger { color: #c0392b; }
      .confirm { font-size: 12px; color: #c0392b; font-weight: 600; }

      .seg { display: inline-flex; flex-wrap: wrap; gap: 6px; margin-top: 2px; }
      .seg button {
        background: #f4f4f5; border: 1px solid #e0e0e0; color: #555; display: inline-flex; align-items: center; gap: 6px;
        border-radius: 8px; padding: 8px 14px; font-size: 13px; font-weight: 600; cursor: pointer;
      }
      .seg.small button { padding: 4px 10px; font-size: 12px; }
      .seg button.on { background: #e6f4ec; border-color: #1f6f43; color: #1f6f43; }
      .swatch { width: 12px; height: 12px; border-radius: 3px; border: 1px solid rgba(0,0,0,0.15); display: inline-block; }
      .chips { display: flex; flex-wrap: wrap; gap: 6px; }
      .chip {
        background: #f4f4f5; border: 1px solid #e0e0e0; color: #555; border-radius: 999px;
        padding: 5px 12px; font-size: 12px; font-weight: 600; cursor: pointer;
      }
      .chip.on { background: #e6f4ec; border-color: #1f6f43; color: #1f6f43; }
      .chip:disabled { cursor: default; opacity: 0.6; }

      .sub-card { border-top: 1px solid #eee; margin-top: 18px; padding-top: 14px; }
      .audit { list-style: none; margin: 8px 0 0; padding: 0; font-size: 12px; font-family: monospace; }
      .audit li { padding: 4px 0; border-bottom: 1px solid #f0f0f0; white-space: pre-wrap; }

      .tbl { width: 100%; border-collapse: collapse; font-size: 13px; }
      .tbl th, .tbl td { text-align: left; padding: 10px 8px; border-bottom: 1px solid #eee; vertical-align: middle; }
      .t-text { font-weight: 600; display: flex; align-items: center; gap: 8px; }
      .dot { width: 10px; height: 10px; border-radius: 50%; flex: none; }
      .row-actions { display: flex; gap: 12px; white-space: nowrap; align-items: center; }
      .pill { padding: 2px 10px; border-radius: 999px; font-size: 11px; font-weight: 600; white-space: nowrap; }
      .pill.st-live { background: #e6f4ec; color: #1f6f43; }
      .pill.st-scheduled { background: #e0edff; color: #0a46b4; }
      .pill.st-ended { background: #f0f0f0; color: #777; }
      .pill.st-paused { background: #fff4e5; color: #b45309; }

      /* Preview */
      .preview-col { position: sticky; top: 24px; }
      .preview-card { margin-bottom: 0; background: #f9fbfa; }
      .phone {
        width: 250px; margin: 14px auto 0; border: 8px solid #111; border-radius: 30px;
        background: #111; position: relative; box-shadow: 0 6px 18px rgba(0,0,0,0.2);
      }
      .phone-notch {
        position: absolute; top: 0; left: 50%; transform: translateX(-50%);
        width: 90px; height: 16px; background: #111; border-radius: 0 0 12px 12px; z-index: 2;
      }
      .phone-screen {
        background: #fff; border-radius: 22px; padding: 30px 10px 20px; min-height: 340px;
        display: flex; flex-direction: column; gap: 10px; position: relative; overflow: hidden;
      }
      .phone-bar { display: flex; flex-direction: column; gap: 6px; }
      .phone-bar span { display: block; height: 8px; border-radius: 4px; background: #eceff1; }
      .phone-bar span.short { width: 55%; }
      .ribbon {
        display: flex; align-items: center; gap: 6px; padding: 7px 8px; border-radius: 8px;
        font-size: 10.5px; font-weight: 600; line-height: 1.25;
      }
      .r-text { flex: 1; min-width: 0; }
      .r-code, .r-chip { border: 1px dashed; border-radius: 4px; padding: 1px 4px; font-size: 9.5px; white-space: nowrap; }
      .r-x { opacity: 0.7; font-size: 10px; }
      .ticket { display: flex; border-radius: 10px; overflow: hidden; min-height: 64px; }
      .t-main { flex: 1; padding: 10px; display: flex; flex-direction: column; justify-content: center; gap: 2px; }
      .t-title { font-size: 18px; font-weight: 800; letter-spacing: 0.02em; }
      .t-sub { font-size: 10px; opacity: 0.9; }
      .t-stub {
        width: 64px; border-left: 2px dashed; display: flex; align-items: center; justify-content: center;
        font-size: 10px; font-weight: 800; writing-mode: vertical-rl; transform: rotate(180deg);
      }
      .book-card {
        position: relative; overflow: hidden; height: 64px; border-radius: 12px; background: #044f60; color: #fff;
        display: flex; align-items: center; padding: 0 12px; font-weight: 700; font-size: 13px;
      }
      .tiles { display: grid; grid-template-columns: repeat(3, 1fr); gap: 6px; }
      .tile {
        position: relative; overflow: hidden; border-radius: 10px; background: #f1f5f4; height: 58px;
        display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 2px; font-size: 16px;
      }
      .tile small { font-size: 8.5px; color: #374151; text-align: center; padding: 0 2px; }
      .svc-row {
        position: relative; overflow: hidden; border-radius: 10px; background: #f1f5f4; padding: 14px 10px;
        font-size: 12px; font-weight: 600; color: #1f2937;
      }
      .sash {
        position: absolute; top: 7px; right: -22px; width: 80px; transform: rotate(45deg);
        text-align: center; font-size: 6.5px; font-weight: 800; padding: 2px 0; letter-spacing: 0.03em;
        box-shadow: 0 1px 2px rgba(0,0,0,0.2); white-space: nowrap; overflow: hidden;
      }
      .sash.big { top: 12px; right: -26px; width: 110px; font-size: 8.5px; padding: 3px 0; }
      .side-tab {
        position: absolute; right: 0; top: 150px; writing-mode: vertical-rl; font-size: 9px; font-weight: 800;
        padding: 8px 4px; border-radius: 6px 0 0 6px; letter-spacing: 0.1em;
      }
      .unlock { font-size: 10.5px; background: #fff8ec; border: 1px solid #f0dcb6; border-radius: 8px; padding: 8px; color: #5a3f17; }
      .unlock .bar { height: 4px; background: #eee; border-radius: 2px; margin-top: 6px; overflow: hidden; }
      .unlock .bar i { display: block; width: 60%; height: 100%; }
      .coupon-box {
        display: flex; justify-content: space-between; font-size: 11px; border: 1px dashed #cbd5e1;
        border-radius: 8px; padding: 8px 10px;
      }
    `,
  ],
})
export class OfferRibbonsPageComponent implements OnInit {
  ribbons: OfferRibbonAdminDto[] = [];
  loading = true;
  listErr = '';
  busyId: string | null = null;
  confirmDeleteId: string | null = null;

  options: OfferRibbonOptions | null = null;
  promos: PromoCode[] = [];
  promosErr = '';
  services: RibbonServiceOption[] = [];
  servicesErr = '';

  editorOpen = false;
  editing: OfferRibbonAdminDto | null = null;
  form: RibbonForm = this.blankForm();
  saving = false;
  editorOk = '';
  editorErr = '';
  previewScreen: PreviewScreen = 'home';
  auditLines: string[] = [];
  auditOpen = false;

  readonly formatIst = formatIst;
  readonly mainScreens = MAIN_SCREENS;
  readonly styleColors = STYLE_COLORS;
  readonly styleKeys: RibbonStyle[] = ['gold', 'teal', 'cream'];

  constructor(
    private svc: OfferRibbonsService,
    public perms: PermissionsService
  ) {}

  ngOnInit(): void {
    this.load();
    this.svc.options().subscribe({
      next: (o) => (this.options = o),
      error: () => (this.options = null),
    });
    this.svc.promos().subscribe({
      next: (rows) => (this.promos = rows),
      error: () => (this.promosErr = 'Could not load coupons.'),
    });
    this.svc.services().subscribe({
      next: (rows) => (this.services = rows),
      error: () => (this.servicesErr = 'Could not load services.'),
    });
  }

  // ── Derived helpers ────────────────────────────────────────────────────────
  get canManage(): boolean {
    return this.perms.has('banners.manage');
  }

  get routes(): RibbonRouteOption[] {
    return this.options?.routes ?? [];
  }

  get colors() {
    return STYLE_COLORS[this.form.style] ?? STYLE_COLORS.gold;
  }

  get selectedPromo(): PromoCode | null {
    return this.promos.find((p) => p.id === this.form.promoCodeId) ?? null;
  }

  get previewCode(): string {
    return this.selectedPromo?.code ?? '';
  }

  get sashOn(): boolean {
    return !!this.form.cornerLabel.trim();
  }

  get previewServices(): RibbonServiceOption[] {
    const list = this.services.slice(0, 6);
    return list.length
      ? list
      : [
          { id: 'x1', name: 'Wash & Fold', emoji: '🧺' },
          { id: 'x2', name: 'Wash & Iron', emoji: '👕' },
          { id: 'x3', name: 'Dry Clean', emoji: '✨' },
        ];
  }

  get countdownPreview(): string {
    if (!this.form.showCountdown) return '';
    const end = istLocalToUtcIso(this.form.endLocal);
    if (!end) return '';
    const ms = new Date(end).getTime() - Date.now();
    if (ms <= 0 || ms > 7 * 24 * 3600 * 1000) return '';
    const h = Math.floor(ms / 3600000);
    return h >= 24 ? `${Math.floor(h / 24)}d ${h % 24}h left` : `${h}h left`;
  }

  get allMainScreens(): boolean {
    return MAIN_SCREENS.every((s) => this.form.screens.includes(s));
  }

  sashOnService(id: string): boolean {
    return this.form.cornerAllServices || this.form.cornerServiceIds.includes(id);
  }

  promoLive(p: PromoCode): boolean {
    const now = Date.now();
    return (
      p.isActive &&
      new Date(p.expiresAt).getTime() > now &&
      (!p.startsAt || new Date(p.startsAt).getTime() <= now)
    );
  }

  readonly placeholderHint =
    'Don’t type amounts: use {discount}, {cap}, {min}, {code} or {offer} and they are filled from the coupon.';

  /** Same placeholder fill the API does (OfferRibbonPolicy.FillFromPromo). */
  fill(t: string): string {
    const p = this.selectedPromo;
    if (!t || !/\{(discount|cap|min|code|offer)\}/.test(t)) return t;
    if (!p) return t + ' (needs a live coupon)';
    const rs = (v: number) => `₹${+v.toFixed(2)}`;
    const discount = p.type === 'PercentDiscount' ? `${+p.value.toFixed(2)}%` : rs(p.value);
    const scope = p.newCustomersOnly ? 'on your first order' : 'on your order';
    const min = p.minOrderAmount > 0 ? ` (min order ${rs(p.minOrderAmount)})` : '';
    const offer =
      p.type === 'PercentDiscount'
        ? `${discount} off${p.maxDiscountAmount ? ` up to ${rs(p.maxDiscountAmount)}` : ''} ${scope}${min}`
        : p.type === 'FlatDiscount'
          ? `${discount} off ${scope}${min}`
          : p.type === 'FreeDelivery' ? `Free delivery ${scope}${min}` : '';
    return t
      .replace(/\{discount\}/g, discount)
      .replace(/\{cap\}/g, p.maxDiscountAmount ? rs(p.maxDiscountAmount) : '')
      .replace(/\{min\}/g, p.minOrderAmount > 0 ? rs(p.minOrderAmount) : '')
      .replace(/\{code\}/g, p.code)
      .replace(/\{offer\}/g, offer)
      .trim();
  }

  promoSummary(p: PromoCode): string {
    const off =
      p.type === 'PercentDiscount'
        ? `${p.value}% off${p.maxDiscountAmount ? ` up to ₹${p.maxDiscountAmount}` : ''}`
        : p.type === 'FlatDiscount'
          ? `₹${p.value} off`
          : p.title;
    return p.minOrderAmount > 0 ? `${off} · min ₹${p.minOrderAmount}` : off;
  }

  screenLabel(s: RibbonScreen): string {
    return SCREEN_LABELS[s] ?? s;
  }

  screensOf(r: OfferRibbonAdminDto): string {
    const s = r.screens ?? [];
    if (MAIN_SCREENS.every((x) => s.includes(x))) {
      return s.includes('order_card') ? 'All screens + tracking card' : 'All screens';
    }
    return s.map((x) => SCREEN_LABELS[x as RibbonScreen]?.replace(/\s*\(.*\)$/, '') ?? x).join(', ') || '—';
  }

  dotColor(r: OfferRibbonAdminDto): string {
    return (STYLE_COLORS as Record<string, { bg: string }>)[r.style]?.bg ?? '#ccc';
  }

  statusLabel(s: string): string {
    return s ? s.charAt(0).toUpperCase() + s.slice(1) : '';
  }

  hasScreen(s: RibbonScreen): boolean {
    return this.form.screens.includes(s);
  }

  toggleScreen(s: RibbonScreen, on: boolean): void {
    const set = new Set(this.form.screens);
    if (on) set.add(s);
    else set.delete(s);
    this.form.screens = Array.from(set);
  }

  setAllMainScreens(on: boolean): void {
    const set = new Set(this.form.screens);
    MAIN_SCREENS.forEach((s) => (on ? set.add(s) : set.delete(s)));
    this.form.screens = Array.from(set);
  }

  toggleAllServices(): void {
    this.form.cornerAllServices = !this.form.cornerAllServices;
  }

  toggleService(id: string): void {
    const ids = this.form.cornerServiceIds;
    this.form.cornerServiceIds = ids.includes(id) ? ids.filter((x) => x !== id) : [...ids, id];
  }

  // ── List ───────────────────────────────────────────────────────────────────
  load(): void {
    this.loading = true;
    this.listErr = '';
    this.svc.list().subscribe({
      next: (rows) => {
        this.ribbons = rows;
        this.loading = false;
      },
      error: (e) => {
        this.listErr = e?.error?.message || 'Failed to load offer ribbons.';
        this.loading = false;
      },
    });
  }

  togglePause(r: OfferRibbonAdminDto): void {
    this.busyId = r.id;
    const call = r.isActive ? this.svc.pause(r.id) : this.svc.resume(r.id);
    call.subscribe({
      next: () => {
        this.busyId = null;
        this.load();
      },
      error: (e) => {
        this.busyId = null;
        this.listErr = e?.error?.message || 'Action failed.';
      },
    });
  }

  remove(r: OfferRibbonAdminDto): void {
    this.busyId = r.id;
    this.svc.delete(r.id).subscribe({
      next: () => {
        this.busyId = null;
        this.confirmDeleteId = null;
        if (this.editing?.id === r.id) this.closeEditor();
        this.load();
      },
      error: (e) => {
        this.busyId = null;
        this.confirmDeleteId = null;
        this.listErr = e?.error?.message || 'Failed to delete offer ribbon.';
      },
    });
  }

  // ── Editor ─────────────────────────────────────────────────────────────────
  private blankForm(): RibbonForm {
    return {
      text: '',
      promoCodeId: '',
      actionType: 'apply_code',
      actionRoute: '',
      actionUrl: '',
      homeStyle: 'ribbon',
      ticketTitle: '',
      ticketSubtitle: '',
      showSideTab: false,
      cornerLabel: '',
      cornerAllServices: false,
      cornerServiceIds: [],
      cornerOnBookCard: false,
      cornerOnRewardsCard: false,
      screens: ['home'],
      startLocal: '',
      endLocal: '',
      audience: 'everyone',
      showCountdown: false,
      dismissible: false,
      style: 'gold',
      displayOrder: 0,
    };
  }

  private fromDto(r: OfferRibbonAdminDto): RibbonForm {
    const ids = r.cornerServiceIds ?? [];
    return {
      text: r.text ?? '',
      promoCodeId: r.promoCodeId ?? '',
      actionType: r.actionType ?? 'apply_code',
      actionRoute: r.actionType === 'route' ? r.actionValue ?? '' : '',
      actionUrl: r.actionType === 'url' ? r.actionValue ?? '' : '',
      homeStyle: r.homeStyle ?? 'ribbon',
      ticketTitle: r.ticketTitle ?? '',
      ticketSubtitle: r.ticketSubtitle ?? '',
      showSideTab: !!r.showSideTab,
      cornerLabel: r.cornerLabel ?? '',
      cornerAllServices: ids.includes('all'),
      cornerServiceIds: ids.filter((x) => x !== 'all'),
      cornerOnBookCard: !!r.cornerOnBookCard,
      cornerOnRewardsCard: !!r.cornerOnRewardsCard,
      screens: [...(r.screens ?? [])],
      startLocal: utcIsoToIstLocal(r.startsAt),
      endLocal: utcIsoToIstLocal(r.endsAt),
      audience: r.audience ?? 'everyone',
      showCountdown: !!r.showCountdown,
      dismissible: false,
      style: r.style ?? 'gold',
      displayOrder: r.displayOrder ?? 0,
    };
  }

  private setAudit(r: OfferRibbonAdminDto | null): void {
    this.auditLines = (r?.auditLog ?? '')
      .split('\n')
      .map((l) => l.trim())
      .filter(Boolean);
  }

  private openEditorWith(form: RibbonForm, editing: OfferRibbonAdminDto | null): void {
    this.form = form;
    this.editing = editing;
    this.editorOpen = true;
    this.editorOk = '';
    this.editorErr = '';
    this.confirmDeleteId = null;
    this.setAudit(editing);
    this.auditOpen = false;
    this.previewScreen = 'home';
    setTimeout(() =>
      document.getElementById('ribbon-editor')?.scrollIntoView({ behavior: 'smooth', block: 'start' })
    );
  }

  openCreate(): void {
    this.openEditorWith(this.blankForm(), null);
  }

  openEdit(r: OfferRibbonAdminDto): void {
    this.openEditorWith(this.fromDto(r), r);
    this.svc.get(r.id).subscribe({
      next: (fresh) => {
        if (this.editing?.id !== fresh.id) return;
        this.editing = fresh;
        this.form = this.fromDto(fresh);
        this.setAudit(fresh);
      },
    });
  }

  closeEditor(): void {
    this.editorOpen = false;
    this.editing = null;
    this.editorErr = '';
    this.editorOk = '';
  }

  // ── Save ───────────────────────────────────────────────────────────────────
  private validate(): string {
    const f = this.form;
    const text = f.text.trim();
    if (!text) return 'Ribbon text is required.';
    if (text.length > 90) return 'Ribbon text must be 90 characters or fewer.';
    if (f.actionType === 'apply_code' && !f.promoCodeId) return 'Choose a coupon to apply on tap.';
    if (f.actionType === 'route') {
      if (!f.actionRoute) return 'Choose the app screen to open.';
      if (this.routes.length && !this.routes.some((r) => r.value === f.actionRoute)) {
        return 'The selected app screen is not in the approved list.';
      }
    }
    if (f.actionType === 'url') {
      const u = f.actionUrl.trim();
      if (!/^https:\/\/\S+$/i.test(u) || u.length > 300) return 'Website link must be an https:// URL under 300 characters.';
    }
    if (f.ticketTitle.trim().length > 30) return 'Ticket title must be 30 characters or fewer.';
    if (f.ticketSubtitle.trim().length > 70) return 'Ticket subtitle must be 70 characters or fewer.';
    if (f.cornerLabel.trim().length > 14) return 'Corner sash label must be 14 characters or fewer.';
    if (!f.screens.length) return 'Choose at least one screen.';
    if (f.startLocal && f.endLocal) {
      const s = istLocalToUtcIso(f.startLocal);
      const e = istLocalToUtcIso(f.endLocal);
      if (s && e && new Date(e).getTime() <= new Date(s).getTime()) return 'End must be after start.';
    }
    if (f.displayOrder == null || Number.isNaN(Number(f.displayOrder))) return 'Display order must be a number.';
    return '';
  }

  private toRequest(isActive: boolean): SaveOfferRibbonRequest {
    const f = this.form;
    const actionValue =
      f.actionType === 'route' ? f.actionRoute : f.actionType === 'url' ? f.actionUrl.trim() : null;
    return {
      text: f.text.trim(),
      promoCodeId: f.promoCodeId || null,
      actionType: f.actionType,
      actionValue: actionValue || null,
      style: f.style,
      homeStyle: f.homeStyle,
      ticketTitle: f.homeStyle === 'ticket' ? f.ticketTitle.trim() || null : null,
      ticketSubtitle: f.homeStyle === 'ticket' ? f.ticketSubtitle.trim() || null : null,
      screens: [...f.screens],
      showSideTab: f.showSideTab,
      cornerLabel: f.cornerLabel.trim() || null,
      cornerServiceIds: f.cornerAllServices ? ['all'] : [...f.cornerServiceIds],
      cornerOnBookCard: f.cornerOnBookCard,
      cornerOnRewardsCard: f.cornerOnRewardsCard,
      audience: f.audience,
      startsAt: istLocalToUtcIso(f.startLocal),
      endsAt: istLocalToUtcIso(f.endLocal),
      showCountdown: f.showCountdown,
      dismissible: false,
      displayOrder: Number(f.displayOrder) || 0,
      isActive,
    };
  }

  save(isActive: boolean): void {
    this.editorOk = '';
    this.editorErr = this.validate();
    if (this.editorErr) return;
    this.saving = true;
    const body = this.toRequest(isActive);
    const call = this.editing ? this.svc.update(this.editing.id, body) : this.svc.create(body);
    call.subscribe({
      next: (saved) => {
        this.saving = false;
        this.editorOk = isActive
          ? saved.status === 'scheduled'
            ? 'Ribbon scheduled.'
            : 'Ribbon published.'
          : 'Draft saved.';
        // Stay on the saved ribbon so further edits update rather than create.
        this.editing = saved;
        this.form = this.fromDto(saved);
        this.setAudit(saved);
        this.load();
      },
      error: (e) => {
        this.saving = false;
        this.editorErr = e?.error?.message || 'Failed to save offer ribbon.';
      },
    });
  }
}
