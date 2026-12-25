import { Component, OnInit, signal } from '@angular/core';
import { CommonModule, DatePipe } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { Observable } from 'rxjs';
import { CustomersService, CustomerDetail, CustomerAccountStatus, CustomerAttribution, CustomerWallet } from './customers.service';
import { statusLabel, statusColor } from '../../shared/order-status';
import { CustomerActivityComponent } from './customer-activity.component';
import { PermissionsService } from '../../core/permissions.service';

@Component({
  selector: 'app-customer-detail',
  standalone: true,
  imports: [CommonModule, FormsModule, RouterLink, DatePipe, CustomerActivityComponent],
  templateUrl: './customer-detail.component.html',
  styleUrl: './customer-detail.component.scss',
})
export class CustomerDetailComponent implements OnInit {
  customerId = '';
  customer = signal<CustomerDetail | null>(null);
  loading = signal(false);
  error = signal<string | null>(null);
  actionMsg = signal<string | null>(null);
  /** "Came from" card; stays hidden if the call fails (e.g. no permission). */
  attribution = signal<CustomerAttribution | null>(null);
  acting = signal(false);
  /** Pezvo Cash history (hidden if the call fails). */
  wallet = signal<CustomerWallet | null>(null);

  // Wallet adjustment form
  walletDirection: 'credit' | 'debit' = 'credit';
  walletAmount: number | null = null;
  walletReason = '';
  walletSaving = signal(false);
  walletMsg = signal<string | null>(null);
  walletError = signal<string | null>(null);

  readonly statusLabel = statusLabel;
  readonly statusColor = statusColor;

  constructor(
    private route: ActivatedRoute,
    private customersService: CustomersService,
    public perms: PermissionsService
  ) {}

  testSaving = signal(false);

  /** Test customer switch: their orders become test orders (left out of reports, rewards, rider pay). */
  setTestCustomer(on: boolean): void {
    const c = this.customer();
    if (!c || this.testSaving()) return;
    this.testSaving.set(true);
    this.customersService.setTestCustomer(c.id, on).subscribe({
      next: (r) => {
        this.testSaving.set(false);
        this.customer.set({ ...c, isTestCustomer: r.isTestCustomer });
        this.actionMsg.set(on
          ? `Marked as a test customer.${r.openOrdersMarked ? ` ${r.openOrdersMarked} open ${r.openOrdersMarked === 1 ? 'order' : 'orders'} marked as test.` : ''}`
          : 'No longer a test customer. Their next orders count as real.');
      },
      error: (e) => {
        this.testSaving.set(false);
        this.customer.set({ ...c });
        this.actionMsg.set(e?.error?.message || 'Could not save.');
      },
    });
  }

  ngOnInit(): void {
    this.customerId = this.route.snapshot.paramMap.get('id') ?? '';
    this.load();
    if (this.customerId)
      this.customersService.attribution(this.customerId).subscribe({
        next: (a) => this.attribution.set(a),
        error: () => this.attribution.set(null),
      });
    this.loadWallet();
  }

  loadWallet(): void {
    if (!this.customerId) return;
    this.customersService.wallet(this.customerId).subscribe({
      next: (w) => this.wallet.set(w),
      error: () => this.wallet.set(null),
    });
  }

  /** Plain words for each kind of Pezvo Cash movement. */
  txnLabel(type: string): string {
    const labels: Record<string, string> = {
      Cashback: 'Cashback', Referral: 'Refer & earn', GoldenHour: 'Golden hour', Streak: 'Daily check-in',
      Game: 'Game', ScratchWin: 'Scratch card', CoinsConverted: 'Coins converted', WelcomeBonus: 'Welcome money',
      WelcomeExpired: 'Welcome money expired', OrderPayment: 'Paid for order', OrderPaymentReversal: 'Order refund',
      AdminAdjustment: 'Admin adjustment', GiftCard: 'Gift card', Refund: 'Refund',
    };
    return labels[type] ?? type;
  }

  load(): void {
    if (!this.customerId) return;
    this.loading.set(true);
    this.error.set(null);
    this.customersService.detail(this.customerId).subscribe({
      next: (d) => {
        this.customer.set(d);
        this.loading.set(false);
      },
      error: (err) => {
        this.error.set(err?.error?.message || 'Failed to load customer');
        this.loading.set(false);
      },
    });
  }

  disable(): void {
    this.runAction(this.customersService.disable(this.customerId), 'Customer disabled.');
  }

  enable(): void {
    this.runAction(this.customersService.enable(this.customerId), 'Customer enabled.');
  }

  softDelete(): void {
    if (
      !confirm(
        'Delete this customer? They will be blocked from logging in. This can be restored later.'
      )
    ) {
      return;
    }
    this.runAction(this.customersService.softDelete(this.customerId), 'Customer deleted.');
  }

  restore(): void {
    this.runAction(this.customersService.restore(this.customerId), 'Customer restored.');
  }

  adjustWallet(): void {
    const c = this.customer();
    if (!c) return;
    this.walletMsg.set(null);
    this.walletError.set(null);
    const amt = Math.round(Number(this.walletAmount) * 100) / 100;
    const reason = this.walletReason.trim();
    if (!Number.isFinite(amt) || amt <= 0) {
      this.walletError.set('Enter an amount greater than ₹0.');
      return;
    }
    if (reason.length < 3) {
      this.walletError.set('Enter a reason (min 3 characters).');
      return;
    }
    const balance = c.walletBalance ?? 0;
    const signed = this.walletDirection === 'debit' ? -amt : amt;
    if (balance + signed < 0) {
      this.walletError.set(`Balance is ₹${balance}; a debit can't take it below ₹0.`);
      return;
    }
    const verb = signed > 0 ? `Credit ₹${amt} to` : `Debit ₹${amt} from`;
    if (!confirm(`${verb} ${c.name || 'this customer'}'s Pezvo Cash?\nReason: ${reason}`)) return;

    this.walletSaving.set(true);
    this.customersService.adjustWallet(this.customerId, signed, reason).subscribe({
      next: (res) => {
        const current = this.customer();
        if (current) this.customer.set({ ...current, walletBalance: res.walletBalance });
        this.loadWallet();
        this.walletMsg.set(
          `${signed > 0 ? 'Credited' : 'Debited'} ₹${amt}. New balance ₹${res.walletBalance}.`
        );
        this.walletAmount = null;
        this.walletReason = '';
        this.walletSaving.set(false);
      },
      error: (err) => {
        this.walletError.set(err?.error?.message || 'Pezvo Cash adjustment failed');
        this.walletSaving.set(false);
      },
    });
  }

  private runAction(
    action$: Observable<CustomerAccountStatus>,
    successMsg: string
  ): void {
    this.acting.set(true);
    this.actionMsg.set(null);
    this.error.set(null);
    action$.subscribe({
      next: (res) => {
        const current = this.customer();
        if (current) {
          this.customer.set({
            ...current,
            isActive: res.isActive,
            isDeleted: res.isDeleted,
          });
        }
        this.actionMsg.set(successMsg);
        this.acting.set(false);
      },
      error: (err) => {
        this.error.set(err?.error?.message || 'Action failed');
        this.acting.set(false);
      },
    });
  }
}
