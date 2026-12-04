import { Component, computed, signal } from '@angular/core';
import { CommonModule, DatePipe } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { Router } from '@angular/router';
import { Lead, LeadsService, LEAD_STATUSES, LeadStatus } from './leads.service';
import { PermissionsService } from '../../core/permissions.service';

/**
 * Website enquiries.
 *
 * Every callback request submitted at pezvo.com lands here. Ops works the
 * list top-down: New → Contacted → Converted (or Rejected). The 15-minute
 * callback promise is printed across the website, so the default view is
 * "New", newest first, with the wait time shown against each row.
 */
@Component({
  selector: 'app-leads-list',
  standalone: true,
  imports: [CommonModule, FormsModule, DatePipe],
  templateUrl: './leads-list.component.html',
  styleUrl: './leads-list.component.scss',
})
export class LeadsListComponent {
  statuses = LEAD_STATUSES;

  items = signal<Lead[]>([]);
  loading = signal(false);
  error = signal<string | null>(null);
  filter = signal<string>('New');
  search = signal('');
  savingId = signal<string | null>(null);
  deletingId = signal<string | null>(null);

  // Server-side pagination.
  page = signal(1);
  pageSize = 20;
  total = signal(0);
  private searchDebounce?: ReturnType<typeof setTimeout>;

  /** Rows come pre-filtered/paginated from the server now. */
  visible = computed(() => this.items());

  /** Count for the "New" tab chip — accurate from the server total on that filter. */
  newCount = computed(() => (this.filter() === 'New' ? this.total() : 0));

  pageCount = computed(() => Math.max(1, Math.ceil(this.total() / this.pageSize)));
  canPrev = computed(() => this.page() > 1);
  canNext = computed(() => this.page() < this.pageCount());
  rangeLabel = computed(() => {
    const t = this.total();
    if (t === 0) return '0';
    const from = (this.page() - 1) * this.pageSize + 1;
    const to = Math.min(this.page() * this.pageSize, t);
    return `${from}–${to} of ${t}`;
  });

  constructor(
    private leads: LeadsService,
    private router: Router,
    public perms: PermissionsService
  ) {
    this.load();
  }

  /** Jump to New Order pre-filled with this caller's name + phone. */
  book(lead: Lead): void {
    this.router.navigate(['/new-order'], {
      queryParams: { name: lead.name, phone: lead.phone, leadId: lead.id },
    });
  }

  load(): void {
    this.loading.set(true);
    this.error.set(null);
    this.leads
      .list({
        status: this.filter() || undefined,
        search: this.search(),
        page: this.page(),
        pageSize: this.pageSize,
      })
      .subscribe({
        next: (res) => {
          this.items.set(res.items);
          this.total.set(res.total);
          this.loading.set(false);
        },
        error: (err) => {
          this.error.set(err?.error?.message || 'Failed to load enquiries');
          this.loading.set(false);
        },
      });
  }

  setFilter(status: string): void {
    this.filter.set(status);
    this.page.set(1);
    this.load();
  }

  /** Debounced server search — resets to page 1. */
  onSearch(value: string): void {
    this.search.set(value);
    clearTimeout(this.searchDebounce);
    this.searchDebounce = setTimeout(() => {
      this.page.set(1);
      this.load();
    }, 350);
  }

  prevPage(): void {
    if (!this.canPrev()) return;
    this.page.update((p) => p - 1);
    this.load();
  }

  nextPage(): void {
    if (!this.canNext()) return;
    this.page.update((p) => p + 1);
    this.load();
  }

  setStatus(lead: Lead, status: LeadStatus): void {
    if (lead.status === status) return;
    this.savingId.set(lead.id);
    this.leads.updateStatus(lead.id, status).subscribe({
      next: () => {
        this.savingId.set(null);
        // Reload so page contents + totals stay correct after the move.
        this.load();
      },
      error: (err) => {
        this.savingId.set(null);
        this.error.set(err?.error?.message || 'Could not update status');
      },
    });
  }

  /** Permanently remove an enquiry (spam / test / duplicate). */
  remove(lead: Lead): void {
    if (!confirm(`Delete enquiry from ${lead.name || 'this contact'}? This cannot be undone.`)) {
      return;
    }
    this.deletingId.set(lead.id);
    this.leads.delete(lead.id).subscribe({
      next: () => {
        this.deletingId.set(null);
        // If we just emptied the last page, step back one.
        if (this.items().length === 1 && this.page() > 1) {
          this.page.update((p) => p - 1);
        }
        this.load();
      },
      error: (err) => {
        this.deletingId.set(null);
        this.error.set(err?.error?.message || 'Could not delete enquiry');
      },
    });
  }

  /** How long this enquiry has been waiting — the promise is 15 minutes. */
  waitedMinutes(lead: Lead): number {
    return Math.max(0, Math.round((Date.now() - new Date(lead.createdAt).getTime()) / 60000));
  }

  waitLabel(lead: Lead): string {
    const m = this.waitedMinutes(lead);
    if (m < 60) return `${m}m ago`;
    if (m < 60 * 24) return `${Math.floor(m / 60)}h ago`;
    return `${Math.floor(m / 1440)}d ago`;
  }

  /** New and already past the promised callback window. */
  isOverdue(lead: Lead): boolean {
    return lead.status === 'New' && this.waitedMinutes(lead) > 15;
  }

  /** App callbacks use an "app-*" source (app-open / app-bubble); everything
   *  else came from the website. */
  isMobile(source?: string | null): boolean {
    return (source ?? '').toLowerCase().startsWith('app');
  }

  /** Core national number — strips any country code / punctuation so app
   *  callbacks (stored as "+9177…") and website leads (stored as "77…") both
   *  render and dial correctly instead of doubling the +91. */
  private nationalNumber(phone: string): string {
    const digits = (phone ?? '').replace(/\D/g, '');
    return digits.length > 10 ? digits.slice(-10) : digits;
  }

  /** "+91 77100 16005" style, never a doubled prefix. */
  displayPhone(lead: Lead): string {
    const n = this.nationalNumber(lead.phone);
    return n ? `+91 ${n}` : lead.phone || '—';
  }

  telHref(lead: Lead): string {
    return `tel:+91${this.nationalNumber(lead.phone)}`;
  }

  whatsappHref(lead: Lead): string {
    const text = encodeURIComponent(
      `Hi ${lead.name}, this is Pezvo calling back about your ${lead.service ?? 'garment care'} enquiry.`
    );
    return `https://wa.me/91${this.nationalNumber(lead.phone)}?text=${text}`;
  }
}
