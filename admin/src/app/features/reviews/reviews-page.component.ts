import { Component, HostListener, OnInit, computed, inject, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { PermissionsService } from '../../core/permissions.service';
import { REVIEW_AREAS, REVIEW_SOURCES, Review, ReviewsService, SaveReviewRequest } from './reviews.service';

interface ReviewForm {
  author: string;
  area: string;
  service: string;
  quote: string;
  rating: number;
  source: string;
  sourceUrl: string;
  isPublished: boolean;
}

const LIMITS = { author: 80, area: 80, service: 80, quote: 600, sourceUrl: 500 };

/** Client-side copy of the API rules, so mistakes show before saving. */
export function reviewFormErrors(f: ReviewForm): string[] {
  const errs: string[] = [];
  if (!f.author.trim()) errs.push('Author is required');
  else if (f.author.trim().length > LIMITS.author) errs.push(`Author must be ${LIMITS.author} characters or fewer`);
  if (!f.quote.trim()) errs.push('Quote is required');
  else if (f.quote.trim().length > LIMITS.quote) errs.push(`Quote must be ${LIMITS.quote} characters or fewer`);
  if (!(f.rating >= 1 && f.rating <= 5)) errs.push('Rating must be between 1 and 5');
  if (f.area.trim().length > LIMITS.area) errs.push(`Area must be ${LIMITS.area} characters or fewer`);
  if (f.service.trim().length > LIMITS.service) errs.push(`Service must be ${LIMITS.service} characters or fewer`);
  const url = f.sourceUrl.trim();
  if (url && !/^https:\/\/[^\s/]+\.[^\s]+$/i.test(url)) errs.push('Source link must start with https://');
  return errs;
}

@Component({
  selector: 'app-reviews-page',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="page">
      <div class="page-head">
        <div>
          <h1>Customer reviews</h1>
          <p class="sub">Reviews shown on the pezvo.in home page, in this order.</p>
        </div>
        <button class="primary" *ngIf="canManage" (click)="openCreate()">+ Add review</button>
      </div>

      <p class="note" role="note">
        Only add real reviews from real customers (for example copied from Google reviews or WhatsApp,
        with their permission). Published reviews show on pezvo.in.
      </p>

      <p class="err" role="alert" *ngIf="error()">{{ error() }}</p>

      <div class="card">
        <div class="card-head">
          <h2>{{ reviews().length }} {{ reviews().length === 1 ? 'review' : 'reviews' }}</h2>
          <span class="muted">{{ publishedCount() }} published</span>
        </div>

        <p *ngIf="loading()" aria-live="polite">Loading…</p>

        <div class="tbl-wrap" *ngIf="!loading() && reviews().length">
          <table class="tbl">
            <caption class="sr-only">Customer reviews, in the order they show on the website</caption>
            <thead>
              <tr>
                <th scope="col">Order</th>
                <th scope="col">Customer</th>
                <th scope="col">Review</th>
                <th scope="col">Rating</th>
                <th scope="col">Source</th>
                <th scope="col">Published</th>
                <th scope="col" *ngIf="canManage"><span class="sr-only">Actions</span></th>
              </tr>
            </thead>
            <tbody>
              <tr *ngFor="let r of reviews(); let i = index; let last = last">
                <td class="order">
                  <span class="pos">{{ i + 1 }}</span>
                  <ng-container *ngIf="canManage">
                    <button class="icon" type="button" (click)="move(r, 'up')" [disabled]="i === 0 || busy()"
                      [attr.aria-label]="'Move review by ' + r.author + ' up'">▲</button>
                    <button class="icon" type="button" (click)="move(r, 'down')" [disabled]="last || busy()"
                      [attr.aria-label]="'Move review by ' + r.author + ' down'">▼</button>
                  </ng-container>
                </td>
                <td>
                  <div class="name">{{ r.author }}</div>
                  <div class="muted">{{ [r.area, r.service].filter(truthy).join(' · ') || '—' }}</div>
                </td>
                <td class="quote">“{{ r.quote }}”</td>
                <td>
                  <span class="stars" [attr.aria-label]="r.rating + ' out of 5 stars'" role="img">
                    <span *ngFor="let s of stars" aria-hidden="true" [class.on]="s <= r.rating">★</span>
                  </span>
                </td>
                <td>
                  <a *ngIf="r.sourceUrl; else plainSource" [href]="r.sourceUrl" target="_blank" rel="noopener noreferrer">
                    {{ r.source || 'Link' }}<span class="sr-only"> (opens in a new tab)</span>
                  </a>
                  <ng-template #plainSource>{{ r.source || '—' }}</ng-template>
                </td>
                <td>
                  <label class="switch" *ngIf="canManage; else pubPill">
                    <input type="checkbox" role="switch" [checked]="r.isPublished" [disabled]="busy()"
                      (change)="togglePublished(r)"
                      [attr.aria-label]="'Show review by ' + r.author + ' on pezvo.in'" />
                    <span class="track" aria-hidden="true"></span>
                    <span class="sw-txt">{{ r.isPublished ? 'On' : 'Off' }}</span>
                  </label>
                  <ng-template #pubPill>
                    <span class="pill" [class.on]="r.isPublished">{{ r.isPublished ? 'Published' : 'Hidden' }}</span>
                  </ng-template>
                </td>
                <td class="row-actions" *ngIf="canManage">
                  <button class="link" type="button" (click)="openEdit(r)" [attr.aria-label]="'Edit review by ' + r.author">Edit</button>
                  <button class="link danger" type="button" (click)="remove(r)" [disabled]="busy()"
                    [attr.aria-label]="'Delete review by ' + r.author">Delete</button>
                </td>
              </tr>
            </tbody>
          </table>
        </div>

        <p *ngIf="!loading() && !reviews().length && !error()" class="muted empty">
          No reviews yet. When a customer leaves a good review on Google or sends one on WhatsApp,
          ask if you may use it, then add it here.
        </p>
      </div>

      <!-- Add / edit -->
      <div class="overlay" *ngIf="formOpen()" (click)="close()">
        <div class="modal" role="dialog" aria-modal="true" aria-labelledby="review-form-title" (click)="$event.stopPropagation()">
          <h2 id="review-form-title">{{ editing() ? 'Edit review' : 'Add review' }}</h2>
          <form (ngSubmit)="save()" novalidate>
            <div class="grid">
              <label>
                Author *
                <input name="author" [(ngModel)]="form.author" [maxlength]="limits.author" required
                  placeholder="Asha K." autocomplete="off" />
                <span class="hint">First name and initial is fine.</span>
              </label>
              <label>
                Area
                <input name="area" [(ngModel)]="form.area" [maxlength]="limits.area" list="review-areas" autocomplete="off"
                  placeholder="Palava" />
                <datalist id="review-areas"><option *ngFor="let a of areas" [value]="a"></option></datalist>
              </label>
              <label>
                Service
                <input name="service" [(ngModel)]="form.service" [maxlength]="limits.service" list="review-services"
                  autocomplete="off" placeholder="Wash + Iron" />
                <datalist id="review-services"><option *ngFor="let s of services()" [value]="s"></option></datalist>
              </label>
              <label>
                Rating *
                <select name="rating" [(ngModel)]="form.rating">
                  <option *ngFor="let s of starsDesc" [ngValue]="s">{{ s }} {{ s === 1 ? 'star' : 'stars' }}</option>
                </select>
              </label>
              <label class="wide">
                Review *
                <textarea name="quote" rows="4" [(ngModel)]="form.quote" [maxlength]="limits.quote" required
                  placeholder="Paste the customer's words exactly"></textarea>
                <span class="hint">{{ form.quote.length }}/{{ limits.quote }}</span>
              </label>
              <label>
                Source
                <select name="source" [(ngModel)]="form.source">
                  <option value="">— not set —</option>
                  <option *ngFor="let s of sources" [value]="s">{{ s }}</option>
                </select>
              </label>
              <label>
                Source link
                <input name="sourceUrl" type="url" [(ngModel)]="form.sourceUrl" [maxlength]="limits.sourceUrl"
                  placeholder="https://g.co/kgs/…" autocomplete="off" />
                <span class="hint">Optional. Must start with https://</span>
              </label>
            </div>
            <label class="check">
              <input type="checkbox" name="isPublished" [(ngModel)]="form.isPublished" />
              Show on pezvo.in
            </label>

            <ul class="err" role="alert" *ngIf="formErrors().length">
              <li *ngFor="let e of formErrors()">{{ e }}</li>
            </ul>

            <div class="actions">
              <button class="primary" type="submit" [disabled]="saving()">
                {{ saving() ? 'Saving…' : (editing() ? 'Save changes' : 'Add review') }}
              </button>
              <button class="link" type="button" (click)="close()">Cancel</button>
            </div>
          </form>
        </div>
      </div>
    </div>
  `,
  styles: [
    `
      .page { padding: 24px; max-width: 1100px; }
      .page-head { display: flex; justify-content: space-between; align-items: flex-start; gap: 16px; }
      h1 { margin: 0 0 4px; font-size: 22px; }
      .sub { color: var(--text-muted); margin: 0 0 14px; }
      .note {
        margin: 0 0 18px; padding: 12px 14px; border-radius: 10px; font-size: 13.5px; line-height: 1.45;
        background: #fff8e6; color: #5a3f17; border: 1px solid #f2d9b0;
      }
      .card {
        background: #fff; border: 1px solid #e6e6e6; border-radius: 12px;
        padding: 20px; margin-bottom: 20px; color: #1f2937;
      }
      .card-head { display: flex; align-items: baseline; justify-content: space-between; margin-bottom: 12px; }
      h2 { font-size: 15px; margin: 0; }
      .tbl-wrap { overflow-x: auto; }
      .tbl { width: 100%; border-collapse: collapse; font-size: 13px; }
      .tbl th, .tbl td { text-align: left; padding: 10px 8px; border-bottom: 1px solid #eee; vertical-align: top; }
      .tbl th { font-size: 12px; color: #555; font-weight: 600; }
      .order { white-space: nowrap; }
      .pos { display: inline-block; min-width: 18px; font-weight: 700; color: #6b7280; }
      .name { font-weight: 700; }
      .quote { max-width: 360px; color: #374151; line-height: 1.4; }
      .muted { color: #6b7280; }
      .empty { margin: 4px 0 0; line-height: 1.5; }
      .stars { white-space: nowrap; color: #d1d5db; font-size: 14px; letter-spacing: 1px; }
      .stars .on { color: #b7791f; }
      .pill { padding: 2px 10px; border-radius: 999px; font-size: 11px; font-weight: 600; background: #f0f0f0; color: #666; }
      .pill.on { background: #e6f4ec; color: #1f6f43; }
      .row-actions { white-space: nowrap; }
      .row-actions button + button { margin-left: 12px; }
      button.primary {
        background: #044f60; color: #fff; border: none; border-radius: 8px;
        padding: 10px 18px; font-weight: 600; cursor: pointer; min-height: 40px;
      }
      button.primary:disabled { opacity: 0.6; cursor: default; }
      button.link { background: none; border: none; color: #044f60; cursor: pointer; font-weight: 600; padding: 6px 2px; }
      button.link.danger { color: #b42318; }
      button.icon {
        width: 28px; height: 28px; margin-left: 2px; border: 1px solid #d4d4d4; border-radius: 6px;
        background: #fff; color: #044f60; cursor: pointer; font-size: 10px;
      }
      button:disabled { opacity: .4; cursor: default; }
      button:focus-visible, a:focus-visible, input:focus-visible, select:focus-visible, textarea:focus-visible {
        outline: 3px solid #0e7490; outline-offset: 2px;
      }
      a { color: #044f60; font-weight: 600; }
      .switch { display: inline-flex; align-items: center; gap: 8px; cursor: pointer; position: relative; }
      .switch input { position: absolute; opacity: 0; width: 36px; height: 20px; margin: 0; cursor: pointer; }
      .track { width: 36px; height: 20px; border-radius: 999px; background: #d1d5db; position: relative; transition: background .15s; }
      .track::after {
        content: ''; position: absolute; top: 2px; left: 2px; width: 16px; height: 16px; border-radius: 50%;
        background: #fff; transition: transform .15s; box-shadow: 0 1px 2px rgba(0,0,0,.2);
      }
      .switch input:checked + .track { background: #1f6f43; }
      .switch input:checked + .track::after { transform: translateX(16px); }
      .switch input:focus-visible + .track { outline: 3px solid #0e7490; outline-offset: 2px; }
      .sw-txt { font-size: 12px; color: #374151; min-width: 22px; }
      .err { color: #b42318; font-size: 13px; }
      ul.err { margin: 12px 0 0; padding-left: 18px; }
      .overlay {
        position: fixed; inset: 0; background: rgba(0,0,0,0.45);
        display: flex; align-items: center; justify-content: center; z-index: 50; padding: 20px;
      }
      .modal {
        background: #fff; border-radius: 12px; padding: 24px; width: 100%;
        color: #1f2937; max-width: 720px; max-height: 90vh; overflow: auto;
      }
      .modal h2 { margin: 0 0 16px; font-size: 17px; }
      .grid { display: grid; grid-template-columns: repeat(2, 1fr); gap: 14px; }
      .grid .wide { grid-column: 1 / -1; }
      label { display: flex; flex-direction: column; font-size: 12px; color: #555; gap: 4px; }
      label.check { flex-direction: row; align-items: center; gap: 8px; margin-top: 14px; font-size: 14px; color: #1f2937; }
      input, select, textarea {
        padding: 8px 10px; border: 1px solid #d4d4d4; border-radius: 8px; font-size: 14px; font-family: inherit;
        color: #1f2937; background: #fff;
      }
      textarea { resize: vertical; }
      .hint { font-size: 11.5px; color: #6b7280; }
      .actions { margin-top: 18px; display: flex; align-items: center; gap: 14px; }
      .sr-only { position: absolute; width: 1px; height: 1px; padding: 0; margin: -1px; overflow: hidden; clip: rect(0,0,0,0); border: 0; }
      @media (max-width: 640px) { .page { padding: 16px 12px; } .grid { grid-template-columns: 1fr; } }
      @media (prefers-reduced-motion: reduce) { .track, .track::after { transition: none; } }
    `,
  ],
})
export class ReviewsPageComponent implements OnInit {
  private api = inject(ReviewsService);
  private perms = inject(PermissionsService);

  readonly limits = LIMITS;
  readonly areas = REVIEW_AREAS;
  readonly sources = REVIEW_SOURCES;
  readonly stars = [1, 2, 3, 4, 5];
  readonly starsDesc = [5, 4, 3, 2, 1];
  readonly truthy = (v: unknown) => !!v;

  readonly reviews = signal<Review[]>([]);
  readonly services = signal<string[]>([]);
  readonly loading = signal(true);
  readonly busy = signal(false);
  readonly error = signal<string | null>(null);
  readonly publishedCount = computed(() => this.reviews().filter((r) => r.isPublished).length);

  readonly formOpen = signal(false);
  readonly editing = signal<Review | null>(null);
  readonly saving = signal(false);
  readonly formErrors = signal<string[]>([]);
  form: ReviewForm = this.blank();

  get canManage(): boolean {
    return this.perms.has('marketing.manage');
  }

  ngOnInit(): void {
    this.load();
    this.api.serviceNames().subscribe({ next: (s) => this.services.set(s), error: () => {} });
  }

  load(): void {
    this.loading.set(true);
    this.error.set(null);
    this.api.list().subscribe({
      next: (list) => { this.reviews.set(list); this.loading.set(false); },
      error: (e) => { this.error.set(this.msg(e, 'Could not load reviews')); this.loading.set(false); },
    });
  }

  private blank(): ReviewForm {
    return { author: '', area: '', service: '', quote: '', rating: 5, source: '', sourceUrl: '', isPublished: false };
  }

  private msg(e: any, fallback: string): string {
    const errs: string[] | undefined = e?.error?.errors;
    return errs?.length ? errs.join('. ') : e?.error?.message || fallback;
  }

  openCreate(): void {
    this.editing.set(null);
    this.form = this.blank();
    this.formErrors.set([]);
    this.formOpen.set(true);
  }

  openEdit(r: Review): void {
    this.editing.set(r);
    this.form = {
      author: r.author, area: r.area ?? '', service: r.service ?? '', quote: r.quote, rating: r.rating,
      source: r.source ?? '', sourceUrl: r.sourceUrl ?? '', isPublished: r.isPublished,
    };
    this.formErrors.set([]);
    this.formOpen.set(true);
  }

  @HostListener('document:keydown.escape')
  close(): void {
    if (this.saving()) return;
    this.formOpen.set(false);
  }

  save(): void {
    const errs = reviewFormErrors(this.form);
    this.formErrors.set(errs);
    if (errs.length) return;

    const f = this.form;
    const body: SaveReviewRequest = {
      author: f.author.trim(),
      area: f.area.trim() || null,
      service: f.service.trim() || null,
      quote: f.quote.trim(),
      rating: f.rating,
      source: f.source || null,
      sourceUrl: f.sourceUrl.trim() || null,
      isPublished: f.isPublished,
      sortOrder: 0,
    };
    const editing = this.editing();
    this.saving.set(true);
    (editing ? this.api.update(editing.id, body) : this.api.create(body)).subscribe({
      next: (saved) => {
        this.reviews.update((list) => editing ? list.map((r) => (r.id === saved.id ? saved : r)) : [...list, saved]);
        this.saving.set(false);
        this.formOpen.set(false);
      },
      error: (e) => { this.formErrors.set([this.msg(e, 'Could not save the review')]); this.saving.set(false); },
    });
  }

  togglePublished(r: Review): void {
    this.busy.set(true);
    this.api.setPublished(r.id, !r.isPublished).subscribe({
      next: (saved) => { this.reviews.update((list) => list.map((x) => (x.id === saved.id ? saved : x))); this.busy.set(false); },
      error: (e) => { this.error.set(this.msg(e, 'Could not change it')); this.busy.set(false); this.load(); },
    });
  }

  move(r: Review, dir: 'up' | 'down'): void {
    this.busy.set(true);
    this.api.move(r.id, dir).subscribe({
      next: (list) => { this.reviews.set(list); this.busy.set(false); },
      error: (e) => { this.error.set(this.msg(e, 'Could not move it')); this.busy.set(false); },
    });
  }

  remove(r: Review): void {
    if (!confirm(`Delete the review by ${r.author}? This cannot be undone.${r.isPublished ? ' It will disappear from pezvo.in.' : ''}`)) return;
    this.busy.set(true);
    this.api.delete(r.id).subscribe({
      next: () => { this.reviews.update((list) => list.filter((x) => x.id !== r.id)); this.busy.set(false); },
      error: (e) => { this.error.set(this.msg(e, 'Could not delete it')); this.busy.set(false); },
    });
  }
}
