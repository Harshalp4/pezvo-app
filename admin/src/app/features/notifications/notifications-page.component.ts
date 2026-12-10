import { Component, OnInit } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { BroadcastService, BroadcastHistory } from './broadcast.service';

@Component({
  selector: 'app-notifications-page',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="page">
      <h1>Broadcast Notification</h1>
      <p class="sub">
        Send an in-app notification to every customer. If Firebase push is
        configured in production, it's also delivered as a push notification.
      </p>

      <div class="card">
        <label>
          <span class="lbl">Title</span>
          <input [(ngModel)]="title" maxlength="80" placeholder="e.g. Monsoon offer is live!" />
        </label>
        <label>
          <span class="lbl">Message</span>
          <textarea [(ngModel)]="body" rows="4" maxlength="300"
            placeholder="e.g. Get 20% off all dry cleaning this week with code SAVE20."></textarea>
        </label>

        <div class="actions">
          <button class="primary" (click)="send()" [disabled]="sending || !title.trim() || !body.trim()">
            {{ sending ? 'Sending…' : 'Send to all customers' }}
          </button>
          <span class="ok" *ngIf="resultMsg">{{ resultMsg }}</span>
          <span class="err" *ngIf="errorMsg">{{ errorMsg }}</span>
        </div>
      </div>

      <h2 class="hist-title">Send a test to one customer</h2>
      <div class="card">
        <p class="sub" style="margin:0">Checks that push is set up, then sends “Test from Pezvo” to every device that customer has notifications turned on for. Use your own number.</p>
        <label>
          <span class="lbl">Customer mobile number</span>
          <input [(ngModel)]="testPhone" inputmode="tel" maxlength="16" placeholder="98765 43210" />
        </label>
        <div class="actions">
          <button class="primary" (click)="sendTest()" [disabled]="testing || !testPhone.trim()">{{ testing ? 'Sending…' : 'Send test' }}</button>
        </div>
        <p class="ok" *ngIf="testOk">{{ testOk }}</p>
        <p class="err" *ngIf="testErr">{{ testErr }}</p>
      </div>

      <h2 class="hist-title">Sent notifications</h2>
      <p class="sub" *ngIf="!loadingHistory && history.length === 0">
        No notifications sent yet.
      </p>
      <p class="sub" *ngIf="loadingHistory">Loading…</p>

      <div class="hist-card" *ngFor="let h of history">
        <div class="hist-main">
          <div class="hist-row">
            <strong>{{ h.title }}</strong>
            <span class="when">{{ h.sentAt | date: 'd MMM y, h:mm a' }}</span>
          </div>
          <div class="hist-body">{{ h.body }}</div>
          <div class="hist-meta">
            {{ h.recipientCount }} recipient{{ h.recipientCount === 1 ? '' : 's' }}
            · {{ h.readCount }} read
          </div>
        </div>
        <button class="del" (click)="deleteItem(h)" [disabled]="h.deleting">
          {{ h.deleting ? '…' : 'Delete' }}
        </button>
      </div>
    </div>
  `,
  styles: [
    `
      .page { padding: 24px; max-width: 640px; }
      h1 { margin: 0 0 4px; font-size: 22px; }
      .sub { color: var(--text-muted); margin: 0 0 20px; }
      .card .sub { color: #6b6b6b; }
      .card {
        background: #fff; color: #1f2937; border: 1px solid #e6e6e6; border-radius: 12px;
        padding: 20px; display: flex; flex-direction: column; gap: 16px;
      }
      label { display: flex; flex-direction: column; gap: 4px; }
      .lbl { font-size: 13px; font-weight: 600; color: #333; }
      input, textarea {
        padding: 9px 11px; border: 1px solid #d4d4d4; border-radius: 8px;
        font-size: 14px; font-family: inherit; resize: vertical;
      }
      .actions { display: flex; align-items: center; gap: 12px; }
      button.primary {
        background: #044f60; color: #fff; border: none; border-radius: 8px;
        padding: 10px 18px; font-weight: 600; cursor: pointer;
      }
      button.primary:disabled { opacity: 0.6; cursor: default; }
      .ok { color: #1f6f43; font-size: 13px; }
      .err { color: #c0392b; font-size: 13px; }
      .hist-title { margin: 28px 0 12px; font-size: 17px; }
      .hist-card {
        background: #fff; color: #1f2937; border: 1px solid #e6e6e6; border-radius: 10px;
        padding: 14px 16px; margin-bottom: 10px;
        display: flex; align-items: flex-start; gap: 12px;
      }
      .hist-main { flex: 1; }
      .hist-row { display: flex; justify-content: space-between; gap: 12px; }
      .hist-row strong { font-size: 14px; }
      .when { color: #8a8a8a; font-size: 12px; white-space: nowrap; }
      .hist-body { color: #444; font-size: 13px; margin: 4px 0 6px; }
      .hist-meta { color: #8a8a8a; font-size: 12px; }
      button.del {
        background: #fff; color: #c0392b; border: 1px solid #e3b4ad;
        border-radius: 8px; padding: 6px 12px; font-weight: 600; cursor: pointer;
      }
      button.del:disabled { opacity: 0.6; cursor: default; }
    `,
  ],
})
export class NotificationsPageComponent implements OnInit {
  title = '';
  body = '';
  sending = false;
  resultMsg = '';
  errorMsg = '';

  history: (BroadcastHistory & { deleting?: boolean })[] = [];
  loadingHistory = false;

  testPhone = '';
  testing = false;
  testOk = '';
  testErr = '';

  constructor(private svc: BroadcastService) {}

  sendTest(): void {
    this.testing = true;
    this.testOk = '';
    this.testErr = '';
    this.svc.testPush(this.testPhone).subscribe({
      next: (r) => {
        this.testing = false;
        if (!r.pushReady) { this.testErr = 'Push is not set up on the server yet: the Firebase key was not found. Check the secret file and the Firebase__ServiceAccountKeyPath variable in Render.'; return; }
        if (!r.found) { this.testErr = 'No customer with that number.'; return; }
        if (r.devices === 0) { this.testErr = `${r.name || 'This customer'} has no device with notifications turned on. Turn them on in the app: Profile → Notifications.`; return; }
        if (r.delivered > 0) this.testOk = `Sent to ${r.delivered} of ${r.devices} device${r.devices === 1 ? '' : 's'}. Check the phone or browser.`;
        if (r.failed > 0) this.testErr = `${r.failed} device${r.failed === 1 ? '' : 's'} failed: ${r.errors.join(', ')}.`;
      },
      error: (e) => { this.testing = false; this.testErr = e?.error?.message || 'Could not send the test.'; },
    });
  }

  ngOnInit(): void {
    this.loadHistory();
  }

  loadHistory(): void {
    this.loadingHistory = true;
    this.svc.getHistory().subscribe({
      next: (h) => {
        this.history = h;
        this.loadingHistory = false;
      },
      error: () => {
        this.loadingHistory = false;
      },
    });
  }

  send(): void {
    this.resultMsg = '';
    this.errorMsg = '';
    if (!this.title.trim() || !this.body.trim()) return;
    this.sending = true;
    this.svc.broadcast(this.title.trim(), this.body.trim()).subscribe({
      next: (recipients) => {
        this.sending = false;
        this.resultMsg = `Sent to ${recipients} customer${recipients === 1 ? '' : 's'}.`;
        this.title = '';
        this.body = '';
        this.loadHistory();
      },
      error: (e) => {
        this.sending = false;
        this.errorMsg = e?.error?.message || 'Failed to send broadcast.';
      },
    });
  }

  deleteItem(h: BroadcastHistory & { deleting?: boolean }): void {
    if (!confirm(`Delete the notification "${h.title}"?`)) return;
    h.deleting = true;
    this.svc.deleteBroadcast(h.sentAt, h.title).subscribe({
      next: () => {
        this.history = this.history.filter((x) => x !== h);
      },
      error: () => {
        h.deleting = false;
      },
    });
  }
}
