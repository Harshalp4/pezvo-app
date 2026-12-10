import { Component, OnInit } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { HttpEventType, HttpResponse } from '@angular/common/http';
import { PermissionsService } from '../../core/permissions.service';
import {
  BannersService,
  BannerAdminDto,
  BannerOptions,
  BannerStatRow,
  BannerUploadKind,
  BannerUploadResult,
  SaveBannerRequest,
  BannerSlot,
  BannerActionType,
  BannerMediaType,
} from './banners.service';

/** IST is a fixed +05:30 offset — no DST — so we can shift by a constant. */
const IST_OFFSET_MS = 330 * 60 * 1000;
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

const pad2 = (n: number) => String(n).padStart(2, '0');

/** UTC ISO → "dd MMM yyyy, HH:mm" in IST (browser timezone is never consulted). */
export function formatIst(iso: string | null | undefined): string {
  if (!iso) return '';
  const t = new Date(iso).getTime();
  if (Number.isNaN(t)) return '';
  const d = new Date(t + IST_OFFSET_MS);
  return `${pad2(d.getUTCDate())} ${MONTHS[d.getUTCMonth()]} ${d.getUTCFullYear()}, ${pad2(
    d.getUTCHours()
  )}:${pad2(d.getUTCMinutes())}`;
}

/** UTC ISO → value for a datetime-local input, expressed as IST wall time. */
export function utcIsoToIstLocal(iso: string | null | undefined): string {
  if (!iso) return '';
  const t = new Date(iso).getTime();
  if (Number.isNaN(t)) return '';
  const d = new Date(t + IST_OFFSET_MS);
  return `${d.getUTCFullYear()}-${pad2(d.getUTCMonth() + 1)}-${pad2(d.getUTCDate())}T${pad2(
    d.getUTCHours()
  )}:${pad2(d.getUTCMinutes())}`;
}

/** datetime-local value (treated as IST wall time) → UTC ISO string. */
export function istLocalToUtcIso(local: string | null | undefined): string | undefined {
  if (!local) return undefined;
  const m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})/.exec(local);
  if (!m) return undefined;
  const [, y, mo, d, h, mi] = m.map(Number);
  const utcMs = Date.UTC(y, mo - 1, d, h, mi, 0, 0) - IST_OFFSET_MS;
  return new Date(utcMs).toISOString();
}

type ShowOn = 'both' | 'app' | 'web';

interface BannerForm {
  title: string;
  subtitle: string;
  imageUrl: string;
  wideImageUrl: string;
  mediaType: BannerMediaType;
  videoUrl: string;
  emoji: string;
  gradientStart: string;
  gradientEnd: string;
  actionType: BannerActionType;
  actionRoute: string;
  actionUrl: string;
  displayOrder: number;
  startLocal: string; // IST wall time (datetime-local)
  endLocal: string;
  showOn: ShowOn;
  appSlot: BannerSlot;
  promoCodeId: string;
}

interface UploadState {
  uploading: boolean;
  pct: number;
  error: string;
  width: number | null;
  height: number | null;
  ratioWarn: string;
}

const SLOT_LABELS: Record<string, string> = {
  top: 'Top carousel (2:1)',
  mid: 'Mid-page wide card (3:1)',
  strip: 'Slim strip (5:1)',
};

@Component({
  selector: 'app-banners-page',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="page">
      <div class="page-head">
        <div>
          <h1>Banners</h1>
          <p class="sub">
            Promotional banners shown in the customer app and on the website.
            Times are shown and entered in IST.
          </p>
        </div>
        <button class="primary" *ngIf="canManage && !editorOpen" (click)="openCreate()">
          + New banner
        </button>
      </div>

      <!-- ── Editor ──────────────────────────────────────────────────────── -->
      <div class="card editor" *ngIf="editorOpen" id="banner-editor">
        <div class="card-head">
          <h2>{{ editing ? 'Edit banner' : 'New banner' }}</h2>
          <button class="link" (click)="closeEditor()">Close</button>
        </div>

        <div class="layout">
          <!-- Form column -->
          <div class="form-col">
            <div class="grid2">
              <label>
                Title
                <input [(ngModel)]="form.title" maxlength="200" placeholder="Monsoon special — 20% off" />
              </label>
              <label>
                Subtitle (optional)
                <input [(ngModel)]="form.subtitle" placeholder="On all wash & fold orders" />
              </label>
            </div>

            <label class="block">
              Show on
              <div class="seg">
                <button type="button" [class.on]="form.showOn === 'both'" (click)="form.showOn = 'both'">
                  App + Website
                </button>
                <button type="button" [class.on]="form.showOn === 'app'" (click)="form.showOn = 'app'">
                  App only
                </button>
                <button type="button" [class.on]="form.showOn === 'web'" (click)="form.showOn = 'web'">
                  Website only
                </button>
              </div>
            </label>

            <div class="grid2">
              <label *ngIf="form.showOn !== 'web'">
                App slot
                <select [(ngModel)]="form.appSlot">
                  <option *ngFor="let s of slots" [ngValue]="s">{{ slotLabel(s) }}</option>
                </select>
              </label>
              <label>
                Media type
                <div class="seg">
                  <button type="button" [class.on]="form.mediaType === 'image'" (click)="form.mediaType = 'image'">
                    Image
                  </button>
                  <button type="button" [class.on]="form.mediaType === 'video'" (click)="form.mediaType = 'video'">
                    Short video
                  </button>
                </div>
              </label>
            </div>

            <!-- Uploads -->
            <div class="uploads">
              <div class="upload">
                <div class="upload-label">
                  {{ form.mediaType === 'video' ? 'Poster image (2:1)' : 'App image (2:1)' }}
                </div>
                <div class="upload-row">
                  <input
                    type="file"
                    accept="image/*"
                    [disabled]="up.image.uploading"
                    (change)="onFile($event, 'image')"
                  />
                  <span class="spin" *ngIf="up.image.uploading">Uploading… {{ up.image.pct }}%</span>
                </div>
                <div class="thumb-line" *ngIf="form.imageUrl">
                  <img class="thumb" [src]="form.imageUrl" alt="" />
                  <span class="muted dims" *ngIf="up.image.width">{{ up.image.width }}×{{ up.image.height }}</span>
                  <button class="link danger" type="button" (click)="clearMedia('image')">Remove</button>
                </div>
                <span class="warn" *ngIf="up.image.ratioWarn">{{ up.image.ratioWarn }}</span>
                <span class="err" *ngIf="up.image.error">{{ up.image.error }}</span>
                <span class="hint">Max {{ maxImageMb }} MB.</span>
              </div>

              <div class="upload">
                <div class="upload-label">Wide image (3:1, optional)</div>
                <div class="upload-row">
                  <input
                    type="file"
                    accept="image/*"
                    [disabled]="up.wide.uploading"
                    (change)="onFile($event, 'wide')"
                  />
                  <span class="spin" *ngIf="up.wide.uploading">Uploading… {{ up.wide.pct }}%</span>
                </div>
                <div class="thumb-line" *ngIf="form.wideImageUrl">
                  <img class="thumb wide" [src]="form.wideImageUrl" alt="" />
                  <span class="muted dims" *ngIf="up.wide.width">{{ up.wide.width }}×{{ up.wide.height }}</span>
                  <button class="link danger" type="button" (click)="clearMedia('wide')">Remove</button>
                </div>
                <span class="warn" *ngIf="up.wide.ratioWarn">{{ up.wide.ratioWarn }}</span>
                <span class="err" *ngIf="up.wide.error">{{ up.wide.error }}</span>
                <span class="hint">Used on the website and mid-page cards; falls back to the 2:1 image.</span>
              </div>

              <div class="upload" *ngIf="form.mediaType === 'video'">
                <div class="upload-label">Video (MP4/WebM, silent, ≤6 s)</div>
                <div class="upload-row">
                  <input
                    type="file"
                    accept="video/mp4,video/webm"
                    [disabled]="up.video.uploading"
                    (change)="onFile($event, 'video')"
                  />
                  <span class="spin" *ngIf="up.video.uploading">Uploading… {{ up.video.pct }}%</span>
                </div>
                <div class="thumb-line" *ngIf="form.videoUrl">
                  <video class="thumb" [src]="form.videoUrl" muted playsinline preload="metadata"></video>
                  <span class="muted dims" *ngIf="up.video.width">{{ up.video.width }}×{{ up.video.height }}</span>
                  <button class="link danger" type="button" (click)="clearMedia('video')">Remove</button>
                </div>
                <span class="err" *ngIf="up.video.error">{{ up.video.error }}</span>
                <span class="hint">Max {{ maxVideoMb }} MB. A poster image is required for videos.</span>
              </div>
            </div>

            <div class="grid2">
              <label>
                Fallback emoji (optional)
                <input [(ngModel)]="form.emoji" placeholder="🧺" maxlength="8" />
              </label>
              <label>
                Fallback gradient
                <div class="colors">
                  <input type="color" [(ngModel)]="form.gradientStart" title="Gradient start" />
                  <input type="color" [(ngModel)]="form.gradientEnd" title="Gradient end" />
                  <span class="hint">Shown behind the title when there is no image.</span>
                </div>
              </label>
            </div>

            <!-- Action -->
            <div class="grid2">
              <label>
                When tapped, open
                <select [(ngModel)]="form.actionType">
                  <option value="none">None</option>
                  <option value="route">App screen</option>
                  <option value="url">Website link</option>
                </select>
              </label>
              <label *ngIf="form.actionType === 'route'">
                App screen
                <select [(ngModel)]="form.actionRoute">
                  <option value="">— choose a screen —</option>
                  <option *ngFor="let r of routes" [ngValue]="r.value">{{ r.label }}</option>
                </select>
              </label>
              <label *ngIf="form.actionType === 'url'">
                Website link (https)
                <input [(ngModel)]="form.actionUrl" placeholder="https://pezvo.com/offers" />
              </label>
            </div>

            <!-- Schedule -->
            <div class="grid3">
              <label>
                Live from (IST, optional)
                <input type="datetime-local" [(ngModel)]="form.startLocal" />
              </label>
              <label>
                Live until (IST, optional)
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
                Promo code link (optional)
                <input [(ngModel)]="form.promoCodeId" placeholder="Promo code id" />
                <span class="hint">Attribute banner taps to a coupon campaign.</span>
              </label>
            </div>

            <div class="actions">
              <button class="secondary" (click)="save(false)" [disabled]="saving || anyUploading">
                {{ saving ? 'Saving…' : 'Save as draft' }}
              </button>
              <button class="primary" (click)="save(true)" [disabled]="saving || anyUploading">
                {{ saving ? 'Saving…' : form.startLocal ? 'Schedule' : 'Publish' }}
              </button>
              <button class="link" (click)="closeEditor()">Cancel</button>
              <span class="ok" *ngIf="editorOk">{{ editorOk }}</span>
              <span class="err" *ngIf="editorErr">{{ editorErr }}</span>
            </div>

            <!-- Stats (edit only) -->
            <div class="sub-card" *ngIf="editing">
              <h3>Last 30 days</h3>
              <p *ngIf="statsLoading" class="muted">Loading…</p>
              <ng-container *ngIf="!statsLoading">
                <div class="totals">
                  <div class="tot"><span class="tot-n">{{ statsTotals.views | number }}</span><span class="tot-l">views</span></div>
                  <div class="tot"><span class="tot-n">{{ statsTotals.clicks | number }}</span><span class="tot-l">clicks</span></div>
                  <div class="tot"><span class="tot-n">{{ statsTotals.ctr }}</span><span class="tot-l">CTR</span></div>
                </div>
                <table class="tbl small" *ngIf="stats.length">
                  <thead>
                    <tr><th>Date</th><th>Surface</th><th>Views</th><th>Clicks</th></tr>
                  </thead>
                  <tbody>
                    <tr *ngFor="let s of stats">
                      <td>{{ s.date | slice: 0 : 10 }}</td>
                      <td>{{ s.surface === 'app' ? 'App' : 'Website' }}</td>
                      <td>{{ s.views }}</td>
                      <td>{{ s.clicks }}</td>
                    </tr>
                  </tbody>
                </table>
                <p class="muted" *ngIf="!stats.length">No impressions recorded yet.</p>
              </ng-container>
            </div>

            <!-- Audit log (edit only) -->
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
                  <button type="button" [class.on]="previewMode === 'app'" (click)="previewMode = 'app'">App</button>
                  <button type="button" [class.on]="previewMode === 'web'" (click)="previewMode = 'web'">Website</button>
                </div>
              </div>

              <!-- App: phone frame with 2:1 card -->
              <div class="phone" *ngIf="previewMode === 'app'">
                <div class="phone-notch"></div>
                <div class="phone-screen">
                  <div class="phone-bar"><span></span><span class="short"></span></div>
                  <div
                    class="app-banner"
                    [class.strip]="form.appSlot === 'strip'"
                    [class.mid]="form.appSlot === 'mid'"
                    [style.background]="previewGradient"
                  >
                    <img *ngIf="previewAppImage" [src]="previewAppImage" alt="" />
                    <div class="fallback" *ngIf="!previewAppImage">
                      <span class="fb-emoji" *ngIf="form.emoji">{{ form.emoji }}</span>
                      <span class="fb-title">{{ form.title || 'Banner title' }}</span>
                      <span class="fb-sub" *ngIf="form.subtitle">{{ form.subtitle }}</span>
                    </div>
                    <span class="play" *ngIf="form.mediaType === 'video'">▶</span>
                  </div>
                  <div class="phone-bar"><span></span><span></span><span class="short"></span></div>
                </div>
              </div>

              <!-- Website: 3:1 strip -->
              <div class="web-frame" *ngIf="previewMode === 'web'">
                <div class="web-chrome"><i></i><i></i><i></i></div>
                <div class="web-banner" [style.background]="previewGradient">
                  <img *ngIf="previewWebImage" [src]="previewWebImage" alt="" />
                  <div class="fallback" *ngIf="!previewWebImage">
                    <span class="fb-emoji" *ngIf="form.emoji">{{ form.emoji }}</span>
                    <span class="fb-title">{{ form.title || 'Banner title' }}</span>
                    <span class="fb-sub" *ngIf="form.subtitle">{{ form.subtitle }}</span>
                  </div>
                  <span class="play" *ngIf="form.mediaType === 'video'">▶</span>
                </div>
              </div>

              <p class="hint" *ngIf="previewMode === 'app' && form.showOn === 'web'">
                This banner is set to Website only.
              </p>
              <p class="hint" *ngIf="previewMode === 'web' && form.showOn === 'app'">
                This banner is set to App only.
              </p>
            </div>
          </div>
        </div>
      </div>

      <!-- ── List ────────────────────────────────────────────────────────── -->
      <div class="card">
        <div class="card-head">
          <h2 style="margin:0">All banners</h2>
          <button class="link" (click)="load()" [disabled]="loading">Refresh</button>
        </div>
        <p class="err" *ngIf="listErr" style="margin-top:12px">{{ listErr }}</p>
        <p *ngIf="loading" style="margin-top:12px">Loading…</p>
        <table *ngIf="!loading && banners.length" class="tbl" style="margin-top:12px">
          <thead>
            <tr>
              <th></th>
              <th>Title</th>
              <th>Where</th>
              <th>Live window (IST)</th>
              <th>Status</th>
              <th>Views / Clicks</th>
              <th *ngIf="canManage"></th>
            </tr>
          </thead>
          <tbody>
            <tr *ngFor="let b of banners">
              <td class="thumb-cell">
                <div class="list-thumb" [style.background]="gradientOf(b)">
                  <img *ngIf="b.imageUrl" [src]="b.imageUrl" alt="" />
                  <span class="play" *ngIf="b.mediaType === 'video'">▶</span>
                </div>
              </td>
              <td>
                <div class="t-title">{{ b.title }}</div>
                <div class="muted" *ngIf="b.subtitle">{{ b.subtitle }}</div>
              </td>
              <td>{{ whereOf(b) }}</td>
              <td class="nowrap">
                <span *ngIf="b.startDate || b.endDate">
                  {{ b.startDate ? formatIst(b.startDate) : 'Now' }} →
                  {{ b.endDate ? formatIst(b.endDate) : 'No end' }}
                </span>
                <span class="muted" *ngIf="!b.startDate && !b.endDate">Always</span>
              </td>
              <td>
                <span class="pill" [ngClass]="'st-' + b.status">{{ statusLabel(b.status) }}</span>
              </td>
              <td class="nowrap">{{ b.views | number }} / {{ b.clicks | number }}</td>
              <td class="row-actions" *ngIf="canManage">
                <ng-container *ngIf="confirmDeleteId !== b.id">
                  <button class="link" (click)="openEdit(b)">Edit</button>
                  <button class="link" (click)="togglePause(b)" [disabled]="busyId === b.id">
                    {{ b.isActive ? 'Pause' : 'Resume' }}
                  </button>
                  <button class="link" (click)="duplicate(b)">Duplicate</button>
                  <button class="link danger" (click)="confirmDeleteId = b.id">Delete</button>
                </ng-container>
                <ng-container *ngIf="confirmDeleteId === b.id">
                  <span class="confirm">Are you sure?</span>
                  <button class="link danger" (click)="remove(b)" [disabled]="busyId === b.id">
                    {{ busyId === b.id ? 'Deleting…' : 'Delete' }}
                  </button>
                  <button class="link" (click)="confirmDeleteId = null">Cancel</button>
                </ng-container>
              </td>
            </tr>
          </tbody>
        </table>
        <p *ngIf="!loading && !banners.length && !listErr" class="muted" style="margin-top:12px">
          No banners yet.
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
      h3 { font-size: 13px; margin: 0 0 10px; color: #374151; }
      .card-head { display: flex; align-items: center; justify-content: space-between; gap: 12px; }
      .layout { display: grid; grid-template-columns: 1fr 360px; gap: 20px; align-items: start; margin-top: 12px; }
      @media (max-width: 1000px) { .layout { grid-template-columns: 1fr; } }
      .grid2 { display: grid; grid-template-columns: 1fr 1fr; gap: 14px; margin-bottom: 14px; }
      .grid3 { display: grid; grid-template-columns: 1fr 1fr 1fr; gap: 14px; margin-bottom: 14px; }
      @media (max-width: 700px) { .grid2, .grid3 { grid-template-columns: 1fr; } }
      label { display: flex; flex-direction: column; font-size: 12px; color: #555; gap: 4px; }
      .block { margin-bottom: 14px; }
      input, select, textarea {
        padding: 8px 10px; border: 1px solid #d4d4d4; border-radius: 8px; font-size: 14px;
        font-family: inherit; color: #1f2937; background: #fff;
      }
      input[type="file"] { padding: 6px; font-size: 12px; }
      input[type="color"] { padding: 0; width: 36px; height: 30px; border-radius: 6px; cursor: pointer; }
      .colors { display: flex; align-items: center; gap: 8px; }
      .hint { font-size: 11px; color: #6b7280; }
      .warn { font-size: 12px; color: #b45309; }
      .ok { color: #1f6f43; font-size: 13px; }
      .err { color: #c0392b; font-size: 13px; }
      .muted { color: #6b7280; }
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

      /* Segmented control */
      .seg { display: inline-flex; flex-wrap: wrap; gap: 6px; margin-top: 2px; }
      .seg button {
        background: #f4f4f5; border: 1px solid #e0e0e0; color: #555;
        border-radius: 8px; padding: 8px 14px; font-size: 13px; font-weight: 600; cursor: pointer;
      }
      .seg.small button { padding: 4px 10px; font-size: 12px; }
      .seg button.on { background: #e6f4ec; border-color: #1f6f43; color: #1f6f43; }

      /* Uploads */
      .uploads { display: grid; grid-template-columns: 1fr 1fr; gap: 14px; margin-bottom: 14px; }
      @media (max-width: 700px) { .uploads { grid-template-columns: 1fr; } }
      .upload {
        border: 1px dashed #d4d4d4; border-radius: 10px; padding: 12px;
        display: flex; flex-direction: column; gap: 6px; background: #fafafa;
      }
      .upload-label { font-size: 12px; font-weight: 600; color: #374151; }
      .upload-row { display: flex; align-items: center; gap: 10px; flex-wrap: wrap; }
      .spin { font-size: 12px; color: #1f6f43; font-weight: 600; }
      .spin::before {
        content: ''; display: inline-block; width: 10px; height: 10px; margin-right: 6px;
        border: 2px solid #1f6f43; border-right-color: transparent; border-radius: 50%;
        animation: spin 0.8s linear infinite; vertical-align: -1px;
      }
      @keyframes spin { to { transform: rotate(360deg); } }
      .thumb-line { display: flex; align-items: center; gap: 10px; }
      .thumb { width: 120px; aspect-ratio: 2 / 1; object-fit: cover; border-radius: 6px; background: #eee; }
      .thumb.wide { aspect-ratio: 3 / 1; }
      .dims { font-size: 11px; }

      /* Sub-cards (stats / audit) */
      .sub-card { border-top: 1px solid #eee; margin-top: 18px; padding-top: 14px; }
      .totals { display: flex; gap: 20px; margin-bottom: 10px; }
      .tot { display: flex; flex-direction: column; }
      .tot-n { font-size: 20px; font-weight: 700; color: #1f2937; }
      .tot-l { font-size: 11px; color: #777; text-transform: uppercase; letter-spacing: 0.04em; }
      .audit { list-style: none; margin: 8px 0 0; padding: 0; font-size: 12px; font-family: monospace; }
      .audit li { padding: 4px 0; border-bottom: 1px solid #f0f0f0; white-space: pre-wrap; }

      /* Table */
      .tbl { width: 100%; border-collapse: collapse; font-size: 13px; }
      .tbl th, .tbl td { text-align: left; padding: 10px 8px; border-bottom: 1px solid #eee; vertical-align: middle; }
      .tbl.small { font-size: 12px; max-width: 480px; }
      .tbl.small th, .tbl.small td { padding: 6px 8px; }
      .t-title { font-weight: 600; }
      .thumb-cell { width: 96px; }
      .list-thumb {
        position: relative; width: 88px; aspect-ratio: 2 / 1; border-radius: 6px; overflow: hidden;
        background: #eee;
      }
      .list-thumb img { width: 100%; height: 100%; object-fit: cover; display: block; }
      .row-actions { display: flex; gap: 12px; white-space: nowrap; align-items: center; }
      .pill { padding: 2px 10px; border-radius: 999px; font-size: 11px; font-weight: 600; white-space: nowrap; }
      .pill.st-live { background: #e6f4ec; color: #1f6f43; }
      .pill.st-scheduled { background: #e0edff; color: #0a46b4; }
      .pill.st-expired { background: #f0f0f0; color: #777; }
      .pill.st-inactive { background: #fff4e5; color: #b45309; }

      /* Preview */
      .preview-col { position: sticky; top: 24px; }
      .preview-card { margin-bottom: 0; background: #f9fbfa; }
      .play {
        position: absolute; right: 6px; bottom: 6px; width: 22px; height: 22px; border-radius: 50%;
        background: rgba(0,0,0,0.55); color: #fff; font-size: 10px; display: flex;
        align-items: center; justify-content: center; padding-left: 2px;
      }
      .fallback {
        position: absolute; inset: 0; display: flex; flex-direction: column; align-items: flex-start;
        justify-content: center; padding: 10px 14px; gap: 2px; color: #fff;
        text-shadow: 0 1px 2px rgba(0,0,0,0.3);
      }
      .fb-emoji { font-size: 20px; line-height: 1; }
      .fb-title { font-size: 14px; font-weight: 700; line-height: 1.2; }
      .fb-sub { font-size: 11px; opacity: 0.9; }

      .phone {
        width: 250px; margin: 14px auto 0; border: 8px solid #111; border-radius: 30px;
        background: #111; position: relative; box-shadow: 0 6px 18px rgba(0,0,0,0.2);
      }
      .phone-notch {
        position: absolute; top: 0; left: 50%; transform: translateX(-50%);
        width: 90px; height: 16px; background: #111; border-radius: 0 0 12px 12px; z-index: 2;
      }
      .phone-screen {
        background: #fff; border-radius: 22px; padding: 30px 12px 20px; min-height: 300px;
        display: flex; flex-direction: column; gap: 12px;
      }
      .phone-bar { display: flex; flex-direction: column; gap: 6px; }
      .phone-bar span { display: block; height: 8px; border-radius: 4px; background: #eceff1; }
      .phone-bar span.short { width: 55%; }
      .app-banner {
        position: relative; width: 100%; aspect-ratio: 2 / 1; border-radius: 12px; overflow: hidden;
        background: #e5e7eb;
      }
      .app-banner.mid { aspect-ratio: 3 / 1; }
      .app-banner.strip { aspect-ratio: 5 / 1; border-radius: 8px; }
      .app-banner img { width: 100%; height: 100%; object-fit: cover; display: block; }

      .web-frame {
        margin-top: 14px; border: 1px solid #d4d4d4; border-radius: 10px; overflow: hidden; background: #fff;
      }
      .web-chrome { display: flex; gap: 5px; padding: 8px 10px; background: #f1f5f9; border-bottom: 1px solid #e2e8f0; }
      .web-chrome i { width: 9px; height: 9px; border-radius: 50%; background: #cbd5e1; display: block; }
      .web-banner {
        position: relative; width: 100%; aspect-ratio: 3 / 1; overflow: hidden; background: #e5e7eb;
      }
      .web-banner img { width: 100%; height: 100%; object-fit: cover; display: block; }
    `,
  ],
})
export class BannersPageComponent implements OnInit {
  banners: BannerAdminDto[] = [];
  loading = true;
  listErr = '';
  busyId: string | null = null;
  confirmDeleteId: string | null = null;

  options: BannerOptions | null = null;

  editorOpen = false;
  editing: BannerAdminDto | null = null;
  form: BannerForm = this.blankForm();
  saving = false;
  editorOk = '';
  editorErr = '';
  previewMode: 'app' | 'web' = 'app';

  up: Record<BannerUploadKind, UploadState> = {
    image: this.blankUpload(),
    wide: this.blankUpload(),
    video: this.blankUpload(),
  };

  stats: BannerStatRow[] = [];
  statsLoading = false;
  statsTotals = { views: 0, clicks: 0, ctr: '0%' };
  auditLines: string[] = [];
  auditOpen = false;

  readonly formatIst = formatIst;

  constructor(private svc: BannersService, public perms: PermissionsService) {}

  ngOnInit(): void {
    this.load();
    this.svc.options().subscribe({
      next: (o) => (this.options = o),
      error: () => {
        // Keep sensible defaults so the form still works if options fail to load.
        this.options = { routes: [], slots: ['top', 'mid', 'strip'], maxImageBytes: 0, maxVideoBytes: 0 };
      },
    });
  }

  // ── Derived helpers ────────────────────────────────────────────────────────
  get canManage(): boolean {
    return this.perms.has('banners.manage');
  }

  get slots(): string[] {
    return this.options?.slots?.length ? this.options.slots : ['top', 'mid', 'strip'];
  }

  get routes() {
    return this.options?.routes ?? [];
  }

  get maxImageMb(): string {
    return this.mb(this.options?.maxImageBytes);
  }

  get maxVideoMb(): string {
    return this.mb(this.options?.maxVideoBytes);
  }

  private mb(bytes: number | undefined): string {
    if (!bytes) return '—';
    return (bytes / (1024 * 1024)).toFixed(bytes % (1024 * 1024) === 0 ? 0 : 1);
  }

  get anyUploading(): boolean {
    return this.up.image.uploading || this.up.wide.uploading || this.up.video.uploading;
  }

  get previewGradient(): string {
    const a = this.form.gradientStart || '#1f6f43';
    const b = this.form.gradientEnd || '#0f3d25';
    return `linear-gradient(135deg, ${a} 0%, ${b} 100%)`;
  }

  get previewAppImage(): string {
    // Mid-page cards prefer the 3:1 art when it exists.
    if (this.form.appSlot === 'mid' && this.form.wideImageUrl) return this.form.wideImageUrl;
    return this.form.imageUrl || '';
  }

  get previewWebImage(): string {
    return this.form.wideImageUrl || this.form.imageUrl || '';
  }

  slotLabel(slot: string): string {
    return SLOT_LABELS[slot] ?? slot;
  }

  statusLabel(s: string): string {
    return s ? s.charAt(0).toUpperCase() + s.slice(1) : '';
  }

  whereOf(b: BannerAdminDto): string {
    const app = b.showOnApp ? `App · ${this.slotLabel(b.appSlot).replace(/\s*\(.*\)$/, '')}` : '';
    const web = b.showOnWebsite ? 'Website' : '';
    return [app, web].filter(Boolean).join(' + ') || '—';
  }

  gradientOf(b: BannerAdminDto): string {
    const a = b.gradientStart || '#1f6f43';
    const c = b.gradientEnd || '#0f3d25';
    return `linear-gradient(135deg, ${a} 0%, ${c} 100%)`;
  }

  // ── List ───────────────────────────────────────────────────────────────────
  load(): void {
    this.loading = true;
    this.listErr = '';
    this.svc.list().subscribe({
      next: (rows) => {
        this.banners = rows;
        this.loading = false;
      },
      error: (e) => {
        this.listErr = e?.error?.message || 'Failed to load banners.';
        this.loading = false;
      },
    });
  }

  togglePause(b: BannerAdminDto): void {
    this.busyId = b.id;
    const call = b.isActive ? this.svc.pause(b.id) : this.svc.resume(b.id);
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

  remove(b: BannerAdminDto): void {
    this.busyId = b.id;
    this.svc.delete(b.id).subscribe({
      next: () => {
        this.busyId = null;
        this.confirmDeleteId = null;
        if (this.editing?.id === b.id) this.closeEditor();
        this.load();
      },
      error: (e) => {
        this.busyId = null;
        this.confirmDeleteId = null;
        this.listErr = e?.error?.message || 'Failed to delete banner.';
      },
    });
  }

  // ── Editor ─────────────────────────────────────────────────────────────────
  private blankForm(): BannerForm {
    return {
      title: '',
      subtitle: '',
      imageUrl: '',
      wideImageUrl: '',
      mediaType: 'image',
      videoUrl: '',
      emoji: '',
      gradientStart: '#1f6f43',
      gradientEnd: '#0f3d25',
      actionType: 'none',
      actionRoute: '',
      actionUrl: '',
      displayOrder: 0,
      startLocal: '',
      endLocal: '',
      showOn: 'both',
      appSlot: 'top',
      promoCodeId: '',
    };
  }

  private blankUpload(): UploadState {
    return { uploading: false, pct: 0, error: '', width: null, height: null, ratioWarn: '' };
  }

  private resetUploads(): void {
    this.up = { image: this.blankUpload(), wide: this.blankUpload(), video: this.blankUpload() };
  }

  private fromDto(b: BannerAdminDto): BannerForm {
    const showOn: ShowOn = b.showOnApp && b.showOnWebsite ? 'both' : b.showOnApp ? 'app' : 'web';
    return {
      title: b.title ?? '',
      subtitle: b.subtitle ?? '',
      imageUrl: b.imageUrl ?? '',
      wideImageUrl: b.wideImageUrl ?? '',
      mediaType: b.mediaType ?? 'image',
      videoUrl: b.videoUrl ?? '',
      emoji: b.emoji ?? '',
      gradientStart: b.gradientStart || '#1f6f43',
      gradientEnd: b.gradientEnd || '#0f3d25',
      actionType: b.actionType ?? 'none',
      actionRoute: b.actionType === 'route' ? b.actionValue ?? '' : '',
      actionUrl: b.actionType === 'url' ? b.actionValue ?? '' : '',
      displayOrder: b.displayOrder ?? 0,
      startLocal: utcIsoToIstLocal(b.startDate),
      endLocal: utcIsoToIstLocal(b.endDate),
      showOn,
      appSlot: b.appSlot ?? 'top',
      promoCodeId: b.promoCodeId ?? '',
    };
  }

  private openEditorWith(form: BannerForm, editing: BannerAdminDto | null): void {
    this.form = form;
    this.editing = editing;
    this.editorOpen = true;
    this.editorOk = '';
    this.editorErr = '';
    this.confirmDeleteId = null;
    this.resetUploads();
    this.stats = [];
    this.statsTotals = { views: 0, clicks: 0, ctr: '0%' };
    this.auditLines = (editing?.auditLog ?? '')
      .split('\n')
      .map((l) => l.trim())
      .filter(Boolean);
    this.auditOpen = false;
    this.previewMode = form.showOn === 'web' ? 'web' : 'app';
    if (editing) this.loadStats(editing.id);
    setTimeout(() =>
      document.getElementById('banner-editor')?.scrollIntoView({ behavior: 'smooth', block: 'start' })
    );
  }

  openCreate(): void {
    this.openEditorWith(this.blankForm(), null);
  }

  openEdit(b: BannerAdminDto): void {
    this.openEditorWith(this.fromDto(b), b);
    // Refresh from the server so the audit log / media are current.
    this.svc.get(b.id).subscribe({
      next: (fresh) => {
        if (this.editing?.id !== fresh.id) return;
        this.editing = fresh;
        this.form = this.fromDto(fresh);
        this.auditLines = (fresh.auditLog ?? '')
          .split('\n')
          .map((l) => l.trim())
          .filter(Boolean);
      },
    });
  }

  duplicate(b: BannerAdminDto): void {
    const f = this.fromDto(b);
    f.title = `${b.title} (copy)`;
    f.startLocal = '';
    f.endLocal = '';
    this.openEditorWith(f, null);
  }

  closeEditor(): void {
    this.editorOpen = false;
    this.editing = null;
    this.editorErr = '';
    this.editorOk = '';
    this.resetUploads();
  }

  clearMedia(kind: BannerUploadKind): void {
    if (kind === 'image') this.form.imageUrl = '';
    if (kind === 'wide') this.form.wideImageUrl = '';
    if (kind === 'video') this.form.videoUrl = '';
    this.up[kind] = this.blankUpload();
  }

  private loadStats(id: string): void {
    this.statsLoading = true;
    this.svc.stats(id, 30).subscribe({
      next: (rows) => {
        this.stats = [...rows].sort((a, b) => (a.date < b.date ? 1 : a.date > b.date ? -1 : 0));
        const views = rows.reduce((s, r) => s + (r.views || 0), 0);
        const clicks = rows.reduce((s, r) => s + (r.clicks || 0), 0);
        const ctr = views > 0 ? `${((clicks / views) * 100).toFixed(1)}%` : '0%';
        this.statsTotals = { views, clicks, ctr };
        this.statsLoading = false;
      },
      error: () => {
        this.stats = [];
        this.statsLoading = false;
      },
    });
  }

  // ── Uploads ────────────────────────────────────────────────────────────────
  onFile(ev: Event, kind: BannerUploadKind): void {
    const input = ev.target as HTMLInputElement;
    const file = input.files?.[0];
    if (!file) return;
    const state = this.blankUpload();
    state.uploading = true;
    this.up[kind] = state;

    this.svc.upload(file, kind).subscribe({
      next: (event) => {
        if (event.type === HttpEventType.UploadProgress && event.total) {
          state.pct = Math.min(99, Math.round((event.loaded / event.total) * 100));
        } else if (event instanceof HttpResponse) {
          const res = event.body?.data as BannerUploadResult | undefined;
          if (!res?.url) {
            state.uploading = false;
            state.error = event.body?.message || 'Upload failed.';
            return;
          }
          state.uploading = false;
          state.pct = 100;
          state.width = res.width || null;
          state.height = res.height || null;
          state.ratioWarn = this.ratioWarning(kind, res.width, res.height);
          if (kind === 'image') this.form.imageUrl = res.url;
          else if (kind === 'wide') this.form.wideImageUrl = res.url;
          else this.form.videoUrl = res.url;
        }
      },
      error: (e) => {
        state.uploading = false;
        state.pct = 0;
        state.error = e?.error?.message || 'Upload failed.';
      },
      complete: () => {
        input.value = '';
      },
    });
  }

  /** Non-blocking amber warning when the aspect ratio is >10% off the target. */
  private ratioWarning(kind: BannerUploadKind, w: number, h: number): string {
    if (!w || !h) return '';
    const expected = kind === 'wide' ? 3 : 2;
    const actual = w / h;
    if (Math.abs(actual - expected) / expected > 0.1) {
      return `Aspect ratio is ${actual.toFixed(2)}:1 — recommended ${expected}:1. It will be cropped to fit.`;
    }
    return '';
  }

  // ── Save ───────────────────────────────────────────────────────────────────
  private validate(): string {
    const f = this.form;
    if (!f.title.trim()) return 'Title is required.';
    if (f.title.trim().length > 200) return 'Title must be 200 characters or fewer.';
    if (f.mediaType === 'video') {
      if (!f.videoUrl) return 'Upload a video for a video banner.';
      if (!f.imageUrl) return 'A poster image (2:1) is required for video banners.';
    }
    if (f.actionType === 'route') {
      if (!f.actionRoute) return 'Choose the app screen to open.';
      if (this.routes.length && !this.routes.some((r) => r.value === f.actionRoute)) {
        return 'The selected app screen is not in the approved list.';
      }
    }
    if (f.actionType === 'url') {
      const u = f.actionUrl.trim();
      if (!/^https:\/\/\S+$/i.test(u)) return 'Website link must be an https:// URL.';
    }
    if (f.startLocal && f.endLocal) {
      const s = istLocalToUtcIso(f.startLocal);
      const e = istLocalToUtcIso(f.endLocal);
      if (s && e && new Date(e).getTime() <= new Date(s).getTime()) {
        return '"Live until" must be after "Live from".';
      }
    }
    if (f.showOn !== 'web' && !this.slots.includes(f.appSlot)) return 'Choose a valid app slot.';
    if (f.displayOrder == null || Number.isNaN(Number(f.displayOrder))) return 'Display order must be a number.';
    return '';
  }

  private toRequest(isActive: boolean): SaveBannerRequest {
    const f = this.form;
    const showOnApp = f.showOn !== 'web';
    const showOnWebsite = f.showOn !== 'app';
    const actionValue =
      f.actionType === 'route' ? f.actionRoute : f.actionType === 'url' ? f.actionUrl.trim() : undefined;
    return {
      title: f.title.trim(),
      subtitle: f.subtitle.trim() || undefined,
      imageUrl: f.imageUrl || undefined,
      wideImageUrl: f.wideImageUrl || undefined,
      mediaType: f.mediaType,
      videoUrl: f.mediaType === 'video' ? f.videoUrl || undefined : undefined,
      emoji: f.emoji.trim() || undefined,
      gradientStart: f.gradientStart || undefined,
      gradientEnd: f.gradientEnd || undefined,
      actionType: f.actionType,
      actionValue: actionValue || undefined,
      displayOrder: Number(f.displayOrder) || 0,
      isActive,
      startDate: istLocalToUtcIso(f.startLocal),
      endDate: istLocalToUtcIso(f.endLocal),
      showOnApp,
      showOnWebsite,
      appSlot: f.appSlot,
      promoCodeId: f.promoCodeId.trim() || null,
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
            ? 'Banner scheduled.'
            : 'Banner published.'
          : 'Draft saved.';
        this.load();
        if (this.editing) {
          this.editing = saved;
          this.form = this.fromDto(saved);
          this.auditLines = (saved.auditLog ?? '')
            .split('\n')
            .map((l) => l.trim())
            .filter(Boolean);
        } else {
          // Stay on the new banner so further edits update rather than create.
          this.editing = saved;
          this.form = this.fromDto(saved);
          this.auditLines = (saved.auditLog ?? '')
            .split('\n')
            .map((l) => l.trim())
            .filter(Boolean);
          this.loadStats(saved.id);
        }
      },
      error: (e) => {
        this.saving = false;
        this.editorErr = e?.error?.message || e?.error?.error || 'Failed to save banner.';
      },
    });
  }
}
