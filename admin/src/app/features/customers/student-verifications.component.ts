import { Component, OnInit, signal } from '@angular/core';
import { CommonModule, DatePipe } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { CustomersService, StudentVerification } from './customers.service';

/**
 * Student discount review queue on the Customers page. Customers upload a
 * college ID in the app; approving gives them the student discount (Settings →
 * Minimum order & charges), rejecting asks them for a new photo, and
 * rejecting an approved student removes the discount.
 */
@Component({
  selector: 'app-student-verifications',
  standalone: true,
  imports: [CommonModule, FormsModule, RouterLink, DatePipe],
  template: `
    <section class="sv-card">
      <header class="sv-head">
        <div>
          <h2>Student verifications</h2>
          <p>College IDs uploaded from the app. Approve to give the student discount.</p>
        </div>
        <div class="sv-tabs">
          @for (t of tabs; track t) {
            <button class="btn sm" [class.active]="status() === t" (click)="setStatus(t)">
              {{ t === 'Pending' ? 'To review' : t }}
              @if (t === 'Pending' && pendingCount() > 0) { <span class="count">{{ pendingCount() }}</span> }
            </button>
          }
        </div>
      </header>

      @if (error(); as e) { <div class="alert">{{ e }}</div> }

      @if (loading() && rows().length === 0) {
        <div class="sv-empty">Loading…</div>
      } @else if (rows().length === 0) {
        <div class="sv-empty">{{ status() === 'Pending' ? 'No college IDs waiting for review.' : 'Nothing here yet.' }}</div>
      } @else {
        <div class="sv-list">
          @for (v of rows(); track v.id) {
            <div class="sv-row">
              <a class="sv-photo" [href]="v.photoUrl" target="_blank" rel="noopener" title="Open full size">
                <img [src]="v.photoUrl" alt="College ID of {{ v.customerName || 'customer' }}" loading="lazy" />
              </a>
              <div class="sv-who">
                <a [routerLink]="['/customers', v.userId]" class="sv-name">{{ v.customerName || '—' }}</a>
                <div class="sv-meta">{{ v.phone || '' }}{{ v.email ? ' · ' + v.email : '' }}</div>
                <div class="sv-meta">Sent {{ v.createdAt | date:'d MMM, h:mm a' }}
                  @if (v.status !== 'Pending') { · {{ v.status }} {{ v.updatedAt | date:'d MMM' }} }
                </div>
                @if (v.reviewNote) { <div class="sv-note">Note: {{ v.reviewNote }}</div> }
              </div>
              <div class="sv-actions">
                @if (v.status !== 'Approved') {
                  <button class="btn sm approve" [disabled]="busy() === v.id" (click)="review(v, true)">Approve</button>
                }
                @if (v.status !== 'Rejected') {
                  <input class="sv-reason" type="text" placeholder="Reason (shown to customer)"
                         [ngModel]="notes[v.id] || ''" (ngModelChange)="notes[v.id] = $event" />
                  <button class="btn sm reject" [disabled]="busy() === v.id" (click)="review(v, false)">
                    {{ v.status === 'Approved' ? 'Remove discount' : 'Reject' }}
                  </button>
                }
              </div>
            </div>
          }
        </div>
      }
    </section>
  `,
  styles: [`
    :host { display: block; margin-bottom: 20px; }
    .sv-card { background: var(--card); border: 1px solid var(--border); border-radius: 12px; padding: 16px; }
    .sv-head { display: flex; justify-content: space-between; align-items: flex-start; gap: 12px; flex-wrap: wrap; margin-bottom: 12px; }
    h2 { margin: 0; font-size: 15px; font-weight: 700; }
    .sv-head p { margin: 4px 0 0; color: var(--text-dim); font-size: 12px; }
    .sv-tabs { display: flex; gap: 6px; flex-wrap: wrap; }
    .btn { padding: 5px 10px; border-radius: 8px; border: 1px solid rgba(var(--line-rgb), 0.22); background: transparent;
           color: var(--text-soft); font-size: 11px; font-weight: 500; cursor: pointer; display: inline-flex; align-items: center; gap: 6px; }
    .btn.active { border-color: var(--accent); color: var(--accent); background: rgba(var(--accent-rgb), 0.08); }
    .btn:disabled { opacity: 0.5; cursor: not-allowed; }
    .btn.approve { border-color: var(--success); color: var(--success-text); }
    .btn.reject { border-color: var(--danger); color: var(--danger-text); }
    .count { background: var(--warn); color: var(--on-accent); border-radius: 999px; padding: 0 6px; font-size: 10px; font-weight: 700; }
    .alert { color: var(--danger-text); font-size: 12px; margin-bottom: 8px; }
    .sv-empty { color: var(--text-dim); font-size: 12px; padding: 8px 0; }
    .sv-list { display: flex; flex-direction: column; gap: 10px; }
    .sv-row { display: grid; grid-template-columns: 96px 1fr auto; gap: 12px; align-items: center;
              border-top: 1px solid var(--border); padding-top: 10px; }
    .sv-photo img { width: 96px; height: 64px; object-fit: cover; border-radius: 6px; background: var(--bg-deep); display: block; }
    .sv-name { color: var(--text-strong); font-weight: 600; font-size: 13px; text-decoration: none; }
    .sv-meta { color: var(--text-muted); font-size: 11px; margin-top: 2px; }
    .sv-note { color: var(--warn-text); font-size: 11px; margin-top: 2px; }
    .sv-actions { display: flex; gap: 6px; align-items: center; flex-wrap: wrap; justify-content: flex-end; }
    .sv-reason { background: var(--input-bg); border: 1px solid var(--border); color: var(--text); border-radius: 6px;
                 padding: 5px 8px; font-size: 11px; width: 190px; }
    @media (max-width: 640px) {
      .sv-row { grid-template-columns: 72px 1fr; }
      .sv-photo img { width: 72px; height: 50px; }
      .sv-actions { grid-column: 1 / -1; justify-content: flex-start; }
      .sv-reason { width: 100%; }
    }
  `],
})
export class StudentVerificationsComponent implements OnInit {
  readonly tabs = ['Pending', 'Approved', 'Rejected'];
  status = signal('Pending');
  rows = signal<StudentVerification[]>([]);
  pendingCount = signal(0);
  loading = signal(false);
  busy = signal<string | null>(null);
  error = signal<string | null>(null);
  notes: Record<string, string> = {};

  constructor(private customers: CustomersService) {}

  ngOnInit(): void {
    this.load();
  }

  setStatus(s: string): void {
    this.status.set(s);
    this.load();
  }

  load(): void {
    this.loading.set(true);
    this.error.set(null);
    this.customers.studentVerifications(this.status()).subscribe({
      next: (rows) => {
        this.rows.set(rows);
        if (this.status() === 'Pending') this.pendingCount.set(rows.length);
        this.loading.set(false);
      },
      error: (err) => {
        this.error.set(err?.error?.message || 'Could not load student verifications');
        this.loading.set(false);
      },
    });
  }

  review(v: StudentVerification, approved: boolean): void {
    const note = (this.notes[v.id] || '').trim() || null;
    if (!approved && v.status === 'Approved'
        && !confirm(`Remove the student discount for ${v.customerName || 'this customer'}?`)) {
      return;
    }
    this.busy.set(v.id);
    this.error.set(null);
    this.customers.reviewStudent(v.id, approved, approved ? null : note).subscribe({
      next: () => {
        this.busy.set(null);
        delete this.notes[v.id];
        this.load();
        if (this.status() !== 'Pending') {
          this.customers.studentVerifications('Pending').subscribe((r) => this.pendingCount.set(r.length));
        }
      },
      error: (err) => {
        this.busy.set(null);
        this.error.set(err?.error?.message || 'Could not save the review');
      },
    });
  }
}
