import { Injectable, signal } from '@angular/core';
import { CustomersService } from './customers.service';

/** How many referrals wait for an admin check (menu badge on Customers). */
@Injectable({ providedIn: 'root' })
export class ReferralCheckCountService {
  readonly count = signal(0);
  private last = 0;

  constructor(private customers: CustomersService) {}

  /** At most once a minute unless forced. Errors leave the old number. */
  refresh(force = false): void {
    const now = Date.now();
    if (!force && now - this.last < 60_000) return;
    this.last = now;
    this.customers.referralChecksCount().subscribe({
      next: (n) => this.count.set(n),
      error: () => {},
    });
  }

  set(n: number): void {
    this.count.set(n);
    this.last = Date.now();
  }
}
