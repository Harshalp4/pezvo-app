import { Component, OnInit, signal } from '@angular/core';
import { CommonModule, DatePipe } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { CustomersService, ReferralCheck } from './customers.service';
import { ReferralCheckCountService } from './referral-check-count.service';
import { PermissionsService } from '../../core/permissions.service';

/**
 * Refer & earn check on the Customers page. When a referred friend's
 * qualifying order (Settings → Rewards (₹) → Refer & earn) is delivered or
 * placed, the ₹ reward waits here ("Check referrals before paying"). Approve
 * credits Pezvo Cash to the person who shared the code; Reject needs a reason,
 * which the referrer sees.
 */
@Component({
  selector: 'app-referral-checks',
  standalone: true,
  imports: [CommonModule, FormsModule, RouterLink, DatePipe],
  template: `
    <section class="rc-card">
      <header class="rc-head">
        <div>
          <h2>Referrals to check</h2>
          <p>The friend's qualifying order is done. Check their mobile number, then approve to add the referral reward to the referrer's Pezvo Cash.</p>
        </div>
        <div class="rc-tabs">
          @for (t of tabs; track t.value) {
            <button class="btn sm" [class.active]="status() === t.value" (click)="setStatus(t.value)">
              {{ t.label }}
              @if (t.value === 'AwaitingCheck' && counter.count() > 0) { <span class="count">{{ counter.count() }}</span> }
            </button>
          }
        </div>
      </header>

      @if (error(); as e) { <div class="alert">{{ e }}</div> }

      @if (loading() && rows().length === 0) {
        <div class="rc-empty">Loading…</div>
      } @else if (rows().length === 0) {
        <div class="rc-empty">{{ status() === 'AwaitingCheck' ? 'No referrals waiting for a check.' : 'Nothing here yet.' }}</div>
      } @else {
        <div class="rc-list">
          @for (r of rows(); track r.id) {
            <div class="rc-row">
              <div class="rc-who">
                <div>
                  <span class="rc-label">Friend</span>
                  <a [routerLink]="['/customers', r.friendUserId]" class="rc-name">{{ r.friendName || '—' }}</a>
                  <span class="rc-phone">{{ r.friendPhone || 'no number' }}</span>
                </div>
                <div>
                  <span class="rc-label">Referred by</span>
                  <a [routerLink]="['/customers', r.referrerUserId]" class="rc-name">{{ r.referrerName || '—' }}</a>
                </div>
                <div class="rc-meta">
                  Order {{ r.firstOrderNumber || '—' }}
                  @if (r.orderAmount != null) { · ₹{{ r.orderAmount | number:'1.0-0' }} }
                  @if (r.orderStatus && r.orderStatus !== 'Delivered') { · {{ r.orderStatus }} }
                  @if (r.firstOrderDeliveredAt) { · delivered {{ r.firstOrderDeliveredAt | date:'d MMM, h:mm a' }} }
                  @if (r.status !== 'AwaitingCheck' && r.checkedAt) { · {{ statusWord(r.status) }} {{ r.checkedAt | date:'d MMM' }} }
                </div>
                @if (r.flags.length) {
                  <div class="rc-flags">
                    @for (f of r.flags; track f.code) { <span class="flag" [title]="f.code">{{ f.label }}</span> }
                  </div>
                } @else {
                  <div class="rc-ok">No warnings from the automatic checks</div>
                }
                @if (r.rejectionReason) { <div class="rc-note">Reason: {{ r.rejectionReason }}</div> }
                @if (r.status === 'Completed') {
                  <div class="rc-meta">
                    @if ((r.rewardRupees ?? 0) > 0) { Paid ₹{{ r.rewardRupees | number:'1.0-0' }} to the referrer@if ((r.friendRewardRupees ?? 0) > 0) { and ₹{{ r.friendRewardRupees | number:'1.0-0' }} to the friend } }
                    @else if (r.coinsEarned > 0) { Paid {{ r.coinsEarned }} coins each (before Pezvo Cash) }
                  </div>
                } @else if (r.status === 'AwaitingCheck' || r.status === 'Pending') {
                  <div class="rc-meta">Reward on hold: ₹{{ (r.rewardRupees ?? 0) | number:'1.0-0' }} for the referrer@if ((r.friendRewardRupees ?? 0) > 0) { · ₹{{ r.friendRewardRupees | number:'1.0-0' }} for the friend }</div>
                }
              </div>
              @if (r.status === 'AwaitingCheck' && canManage) {
                <div class="rc-actions">
                  <button class="btn sm approve" [disabled]="busy() === r.id" (click)="approve(r)">Approve</button>
                  <input class="rc-reason" type="text" maxlength="300" placeholder="Reason (the referrer sees it)"
                         [ngModel]="reasons[r.id] || ''" (ngModelChange)="reasons[r.id] = $event" />
                  <button class="btn sm reject" [disabled]="busy() === r.id" (click)="reject(r)">Reject</button>
                </div>
              }
            </div>
          }
        </div>
      }
    </section>
  `,
  styles: [`
    :host { display: block; margin-bottom: 20px; }
    .rc-card { background: var(--card); border: 1px solid var(--border); border-radius: 12px; padding: 16px; }
    .rc-head { display: flex; justify-content: space-between; align-items: flex-start; gap: 12px; flex-wrap: wrap; margin-bottom: 12px; }
    h2 { margin: 0; font-size: 15px; font-weight: 700; }
    .rc-head p { margin: 4px 0 0; color: var(--text-dim); font-size: 12px; max-width: 560px; }
    .rc-tabs { display: flex; gap: 6px; flex-wrap: wrap; }
    .btn { padding: 5px 10px; border-radius: 8px; border: 1px solid rgba(var(--line-rgb), 0.22); background: transparent;
           color: var(--text-soft); font-size: 11px; font-weight: 500; cursor: pointer; display: inline-flex; align-items: center; gap: 6px; }
    .btn.active { border-color: var(--accent); color: var(--accent); background: rgba(var(--accent-rgb), 0.08); }
    .btn:disabled { opacity: 0.5; cursor: not-allowed; }
    .btn.approve { border-color: var(--success); color: var(--success-text); }
    .btn.reject { border-color: var(--danger); color: var(--danger-text); }
    .count { background: var(--warn); color: var(--on-accent); border-radius: 999px; padding: 0 6px; font-size: 10px; font-weight: 700; }
    .alert { color: var(--danger-text); font-size: 12px; margin-bottom: 8px; }
    .rc-empty { color: var(--text-dim); font-size: 12px; padding: 8px 0; }
    .rc-list { display: flex; flex-direction: column; gap: 10px; }
    .rc-row { display: grid; grid-template-columns: 1fr auto; gap: 12px; align-items: center;
              border-top: 1px solid var(--border); padding-top: 10px; }
    .rc-who { display: flex; flex-direction: column; gap: 3px; }
    .rc-label { color: var(--text-muted); font-size: 11px; margin-right: 6px; }
    .rc-name { color: var(--text-strong); font-weight: 600; font-size: 13px; text-decoration: none; }
    .rc-phone { color: var(--text-soft); font-size: 12px; margin-left: 8px; font-variant-numeric: tabular-nums; }
    .rc-meta { color: var(--text-muted); font-size: 11px; }
    .rc-flags { display: flex; gap: 6px; flex-wrap: wrap; margin-top: 2px; }
    .flag { border: 1px solid var(--warn); color: var(--warn-text); border-radius: 999px; padding: 1px 8px; font-size: 11px; }
    .rc-ok { color: var(--success-text); font-size: 11px; }
    .rc-note { color: var(--warn-text); font-size: 11px; }
    .rc-actions { display: flex; gap: 6px; align-items: center; flex-wrap: wrap; justify-content: flex-end; }
    .rc-reason { background: var(--input-bg); border: 1px solid var(--border); color: var(--text); border-radius: 6px;
                 padding: 5px 8px; font-size: 11px; width: 210px; }
    @media (max-width: 640px) {
      .rc-row { grid-template-columns: 1fr; }
      .rc-actions { justify-content: flex-start; }
      .rc-reason { width: 100%; }
    }
  `],
})
export class ReferralChecksComponent implements OnInit {
  readonly tabs = [
    { value: 'AwaitingCheck', label: 'To check' },
    { value: 'Completed', label: 'Rewarded' },
    { value: 'Rejected', label: 'Not rewarded' },
  ];
  status = signal('AwaitingCheck');
  rows = signal<ReferralCheck[]>([]);
  loading = signal(false);
  busy = signal<string | null>(null);
  error = signal<string | null>(null);
  reasons: Record<string, string> = {};

  readonly canManage: boolean;

  constructor(private customers: CustomersService, public counter: ReferralCheckCountService, perms: PermissionsService) {
    this.canManage = perms.has('customers.manage');
  }

  ngOnInit(): void {
    this.load();
  }

  setStatus(s: string): void {
    this.status.set(s);
    this.load();
  }

  statusWord(s: string): string {
    return s === 'Completed' ? 'rewarded' : s === 'Rejected' ? 'not rewarded' : s.toLowerCase();
  }

  load(): void {
    this.loading.set(true);
    this.error.set(null);
    this.customers.referralChecks(this.status()).subscribe({
      next: (rows) => {
        this.rows.set(rows);
        if (this.status() === 'AwaitingCheck') this.counter.set(rows.length);
        this.loading.set(false);
      },
      error: (err) => {
        this.error.set(err?.error?.message || 'Could not load referrals');
        this.loading.set(false);
      },
    });
  }

  approve(r: ReferralCheck): void {
    const warn = r.flags.length ? `\n\nWarnings:\n- ${r.flags.map((f) => f.label).join('\n- ')}` : '';
    const amount = r.rewardRupees ?? 0;
    if (!confirm(`Add ₹${amount} Pezvo Cash to ${r.referrerName || 'the referrer'} for referring ${r.friendName || 'their friend'}?${warn}`)) return;
    this.run(r, this.customers.approveReferral(r.id));
  }

  reject(r: ReferralCheck): void {
    const reason = (this.reasons[r.id] || '').trim();
    if (!reason) {
      this.error.set('Write a reason first. The referrer will see it.');
      return;
    }
    this.run(r, this.customers.rejectReferral(r.id, reason));
  }

  private run(r: ReferralCheck, call: ReturnType<CustomersService['approveReferral']>): void {
    this.busy.set(r.id);
    this.error.set(null);
    call.subscribe({
      next: () => {
        this.busy.set(null);
        delete this.reasons[r.id];
        this.load();
        this.counter.refresh(true);
      },
      error: (err) => {
        this.busy.set(null);
        this.error.set(err?.error?.message || 'Could not save');
        this.load();
      },
    });
  }
}
