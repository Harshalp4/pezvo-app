import { Component, OnInit } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import {
  StaffService,
  StaffMember,
  StaffRole,
} from './staff.service';

interface StaffForm {
  name: string;
  email: string;
  phone: string;
  role: StaffRole;
}

@Component({
  selector: 'app-staff-page',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="page">
      <div class="head">
        <div>
          <h1>Staff</h1>
          <p class="sub">
            Register operations staff — riders and facility staff. Only emails added
            here can log in to the ops app (a one-time code is emailed to them).
          </p>
        </div>
        <button class="primary" (click)="openAdd()">+ Add staff</button>
      </div>

      <span class="ok banner" *ngIf="successMsg">{{ successMsg }}</span>
      <span class="err banner" *ngIf="errorMsg">{{ errorMsg }}</span>

      <div class="card">
        <p *ngIf="loading">Loading…</p>

        <table *ngIf="!loading && staff.length" class="tbl">
          <thead>
            <tr>
              <th>Name</th>
              <th>Email</th>
              <th>Phone</th>
              <th>Role</th>
              <th>Status</th>
              <th>Created</th>
              <th></th>
            </tr>
          </thead>
          <tbody>
            <tr *ngFor="let s of staff">
              <td class="name">{{ s.name }}</td>
              <td>{{ s.email }}</td>
              <td>{{ s.phone || "—" }}</td>
              <td>
                <span
                  class="pill role"
                  [class.rider]="s.role === 'Rider'"
                  [class.facility]="s.role === 'FacilityStaff'"
                  [class.operator]="s.role === 'Operator'"
                >
                  {{ s.role === 'Rider' ? 'Rider' : s.role === 'Operator' ? 'Operator' : 'Facility' }}
                </span>
              </td>
              <td>
                <span class="pill" [class.on]="s.isActive" [class.off]="!s.isActive">
                  {{ s.isActive ? 'Active' : 'Inactive' }}
                </span>
              </td>
              <td>{{ s.createdAt | date: 'd MMM y' }}</td>
              <td class="row-actions">
                <button class="link" (click)="openEdit(s)">Edit</button>
                <button class="link" [class.danger]="s.isActive" (click)="toggle(s)">
                  {{ s.isActive ? 'Deactivate' : 'Activate' }}
                </button>
              </td>
            </tr>
          </tbody>
        </table>

        <p *ngIf="!loading && !staff.length" class="muted empty">
          No staff yet — add your first rider.
        </p>
      </div>

      <!-- Add / Edit modal -->
      <div class="modal-backdrop" *ngIf="modalOpen" (click)="closeModal()">
        <div class="modal" (click)="$event.stopPropagation()">
          <h3>{{ editing ? 'Edit staff' : 'Add staff' }}</h3>
          <p class="modal-sub" *ngIf="!editing">
            Registers a new staff member. Duplicate email or phone numbers are
            rejected.
          </p>

          <label class="field">
            <span>Name <span class="req">*</span></span>
            <input
              type="text"
              placeholder="Full name"
              [(ngModel)]="form.name"
            />
          </label>

          <label class="field" *ngIf="!editing">
            <span>Email <span class="req">*</span></span>
            <input
              type="email"
              placeholder="name@example.com"
              [(ngModel)]="form.email"
            />
            <span class="muted small">This is their ops-app login. It can't be an email already used for a Pezvo customer or admin login. With Gmail, add +tag before the &#64; (e.g. name+rider&#64;gmail.com); codes still reach the same inbox.</span>
          </label>
          <label class="field" *ngIf="editing">
            <span>Email <span class="muted">(cannot be changed)</span></span>
            <input type="email" [ngModel]="form.email" disabled />
          </label>

          <label class="field">
            <span>Phone <span class="muted">(optional)</span></span>
            <input
              type="tel"
              placeholder="10-digit mobile, e.g. 9876543210"
              maxlength="10"
              [(ngModel)]="form.phone"
            />
          </label>

          <label class="field">
            <span>Role <span class="req">*</span></span>
            <select [(ngModel)]="form.role">
              <option value="Rider">Rider: pickups and deliveries</option>
              <option value="FacilityStaff">Facility Staff: shop work only</option>
              <option value="Operator">Operator: pickups, deliveries and shop work</option>
            </select>
          </label>

          <p class="err" *ngIf="modalError">{{ modalError }}</p>

          <div class="modal-actions">
            <button class="ghost" (click)="closeModal()" [disabled]="saving">
              Cancel
            </button>
            <button class="primary" (click)="submit()" [disabled]="saving">
              {{ saving ? 'Saving…' : editing ? 'Save changes' : 'Add staff' }}
            </button>
          </div>
        </div>
      </div>
    </div>
  `,
  styles: [`.small { font-size: 12px; line-height: 1.4; }`, 
    `
      .page { padding: 24px; max-width: 1100px; }
      .head { display: flex; justify-content: space-between; align-items: flex-start; gap: 16px; margin-bottom: 20px; }
      h1 { margin: 0 0 4px; font-size: 22px; font-weight: 700; color: #e2e8f0; }
      .sub { color: #64748b; margin: 0; font-size: 12px; }
      .card {
        background: #033b48; border: 1px solid rgba(148, 163, 184, 0.12);
        border-radius: 12px; overflow: hidden; margin-bottom: 20px;
      }
      .card > p { padding: 24px 16px; color: #64748b; font-size: 13px; text-align: center; margin: 0; }
      button.primary {
        background: #10b981; color: #033b48; border: none; border-radius: 8px;
        padding: 9px 16px; font-weight: 600; cursor: pointer; white-space: nowrap; font-size: 13px;
      }
      button.primary:hover:not(:disabled) { background: #059669; color: #fff; }
      button.primary:disabled { opacity: 0.5; cursor: default; }
      button.ghost {
        background: transparent; color: #cbd5e1; border: 1px solid rgba(148, 163, 184, 0.22);
        border-radius: 8px; padding: 9px 16px; font-weight: 500; cursor: pointer; font-size: 13px;
      }
      button.ghost:hover:not(:disabled) { border-color: rgba(41, 182, 196, 0.35); color: #29b6c4; }
      button.link { background: none; border: none; color: #29b6c4; cursor: pointer; font-weight: 600; padding: 0; font-size: 13px; }
      button.link.danger { color: #f87171; }
      .row-actions { display: flex; gap: 14px; }
      .ok { color: #10b981; font-size: 13px; }
      .err { color: #f87171; font-size: 13px; }
      .banner { display: block; margin: 0 0 12px; }
      .tbl { width: 100%; border-collapse: collapse; font-size: 13px; }
      .tbl thead { background: rgba(148, 163, 184, 0.05); }
      .tbl th {
        text-align: left; padding: 12px 16px; font-size: 10px; text-transform: uppercase;
        letter-spacing: 0.6px; color: #64748b; font-weight: 600; border-bottom: 1px solid rgba(148, 163, 184, 0.1);
      }
      .tbl td { text-align: left; padding: 13px 16px; color: #cbd5e1; border-bottom: 1px solid rgba(148, 163, 184, 0.05); }
      .tbl tbody tr { transition: background 0.15s; }
      .tbl tbody tr:hover { background: rgba(41, 182, 196, 0.04); }
      .tbl tbody tr:last-child td { border-bottom: none; }
      .name { font-weight: 600; color: #e2e8f0; }
      .muted { color: #475569; }
      .empty { text-align: center; }
      .pill { display: inline-block; padding: 3px 9px; border-radius: 10px; font-size: 11px; font-weight: 600; white-space: nowrap; }
      .pill.on { background: rgba(16, 185, 129, 0.15); color: #10b981; }
      .pill.off { background: rgba(148, 163, 184, 0.15); color: #94a3b8; }
      .pill.role.rider { background: rgba(41, 182, 196, 0.15); color: #29b6c4; }
      .pill.role.facility { background: rgba(245, 158, 11, 0.15); color: #f59e0b; }
      .pill.role.operator { background: rgba(139, 92, 246, 0.15); color: #a78bfa; }

      .modal-backdrop {
        position: fixed; inset: 0; background: rgba(2, 6, 23, 0.72);
        display: flex; align-items: center; justify-content: center; z-index: 100; backdrop-filter: blur(3px);
      }
      .modal {
        background: #033b48; border: 1px solid rgba(148, 163, 184, 0.18); border-radius: 14px;
        padding: 22px; width: 100%; max-width: 440px; color: #e2e8f0;
      }
      .modal h3 { margin: 0 0 6px; font-size: 16px; font-weight: 600; color: #e2e8f0; }
      .modal-sub { color: #64748b; font-size: 12px; margin: 0 0 16px; line-height: 1.5; }
      .field {
        display: flex; flex-direction: column; font-size: 11px; color: #94a3b8; gap: 6px;
        margin-bottom: 12px; text-transform: uppercase; letter-spacing: 0.5px; font-weight: 600;
      }
      .req { color: #ef4444; }
      input, select {
        padding: 9px 12px; background: #020617; border: 1px solid rgba(148, 163, 184, 0.15);
        color: #e2e8f0; border-radius: 8px; font-size: 13px; font-family: inherit; outline: none;
        text-transform: none; letter-spacing: normal; font-weight: 400;
      }
      input::placeholder { color: #475569; }
      input:focus, select:focus { border-color: #29b6c4; }
      input:disabled { background: #033b48; color: #64748b; }
      .modal-actions { display: flex; justify-content: flex-end; gap: 8px; margin-top: 16px; }
    `,
  ],
})
export class StaffPageComponent implements OnInit {
  staff: StaffMember[] = [];
  loading = true;
  successMsg = '';
  errorMsg = '';

  modalOpen = false;
  editing: StaffMember | null = null;
  saving = false;
  modalError = '';
  form: StaffForm = this.blankForm();

  constructor(private svc: StaffService) {}

  ngOnInit(): void {
    this.load();
  }

  private blankForm(): StaffForm {
    return { name: '', email: '', phone: '', role: 'Rider' };
  }

  load(): void {
    this.loading = true;
    this.errorMsg = '';
    this.svc.list().subscribe({
      next: (rows) => {
        this.staff = rows;
        this.loading = false;
      },
      error: (e) => {
        this.errorMsg = e?.error?.message || 'Failed to load staff.';
        this.loading = false;
      },
    });
  }

  openAdd(): void {
    this.editing = null;
    this.form = this.blankForm();
    this.modalError = '';
    this.modalOpen = true;
  }

  openEdit(s: StaffMember): void {
    this.editing = s;
    this.form = { name: s.name, email: s.email, phone: s.phone, role: s.role };
    this.modalError = '';
    this.modalOpen = true;
  }

  closeModal(): void {
    if (this.saving) return;
    this.modalOpen = false;
  }

  private validate(): string | null {
    if (!this.form.name.trim()) return 'Name is required.';
    if (!this.editing) {
      const email = this.form.email.trim();
      if (!email) return 'Email is required.';
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
        return 'Enter a valid email address.';
      }
    }
    const phone = this.form.phone.trim();
    if (phone && !/^[6-9]\d{9}$/.test(phone)) {
      return 'Enter a valid 10-digit Indian mobile number.';
    }
    return null;
  }

  submit(): void {
    this.modalError = '';
    const err = this.validate();
    if (err) {
      this.modalError = err;
      return;
    }
    this.saving = true;
    this.successMsg = '';

    if (this.editing) {
      this.svc
        .update(this.editing.id, {
          name: this.form.name.trim(),
          phone: this.form.phone.trim(),
          role: this.form.role,
        })
        .subscribe({
          next: (updated) => {
            this.saving = false;
            this.modalOpen = false;
            this.successMsg = `${updated.name} updated.`;
            this.load();
          },
          error: (e) => {
            this.saving = false;
            this.modalError =
              e?.error?.message || 'Failed to update staff member.';
          },
        });
      return;
    }

    this.svc
      .create({
        name: this.form.name.trim(),
        email: this.form.email.trim(),
        phone: this.form.phone.trim(),
        role: this.form.role,
      })
      .subscribe({
        next: (created) => {
          this.saving = false;
          this.modalOpen = false;
          this.successMsg = `${created.name} added as ${
            created.role === 'Rider'
              ? 'a rider'
              : created.role === 'Operator'
              ? 'an operator'
              : 'facility staff'
          }.`;
          this.load();
        },
        error: (e) => {
          this.saving = false;
          this.modalError = e?.error?.message || 'Failed to add staff member.';
        },
      });
  }

  toggle(s: StaffMember): void {
    const action = s.isActive ? 'Deactivate' : 'Activate';
    if (!confirm(`${action} ${s.name}?`)) return;
    this.successMsg = '';
    this.errorMsg = '';
    this.svc.update(s.id, { isActive: !s.isActive }).subscribe({
      next: (updated) => {
        s.isActive = updated.isActive;
        this.successMsg = `${updated.name} ${
          updated.isActive ? 'activated' : 'deactivated'
        }.`;
      },
      error: (e) => {
        this.errorMsg =
          e?.error?.message || `Failed to ${action.toLowerCase()} ${s.name}.`;
      },
    });
  }
}
