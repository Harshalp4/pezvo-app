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
  password: string;
}

/** Readable temporary password: no 0/O/1/l/I to misread when said aloud. */
function makeTempPassword(len = 10): string {
  const abc = 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  const out = new Uint32Array(len);
  crypto.getRandomValues(out);
  return Array.from(out, (n) => abc[n % abc.length]).join('');
}

/** "+919876543210" → "98765 43210" for display; editable form wants 10 digits. */
function tenDigits(phone: string): string {
  const d = (phone || '').replace(/\D/g, '');
  return d.length >= 10 ? d.slice(-10) : d;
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
            Only staff added here can sign in to the ops app, with their phone
            number and a password. Give them the temporary password in person;
            the app asks them to choose their own at first sign-in.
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
              <th>Login (phone)</th>
              <th>Password</th>
              <th>Role</th>
              <th>Status</th>
              <th>Created</th>
              <th></th>
            </tr>
          </thead>
          <tbody>
            <tr *ngFor="let s of staff">
              <td class="name">{{ s.name }}</td>
              <td>
                <div>{{ s.phone ? showPhone(s.phone) : '—' }}</div>
                <div class="muted small" *ngIf="s.email">{{ s.email }}</div>
              </td>
              <td>
                <span class="pill off" *ngIf="s.lockedUntil">Locked</span>
                <span class="pill warn" *ngIf="!s.lockedUntil && s.hasPassword && s.mustChangePassword">Temporary</span>
                <span class="pill on" *ngIf="!s.lockedUntil && s.hasPassword && !s.mustChangePassword">Set</span>
                <span class="pill off" *ngIf="!s.hasPassword">Not set</span>
              </td>
              <td>
                <span
                  class="pill role"
                  [class.rider]="s.role === 'Rider'"
                  [class.facility]="s.role === 'FacilityStaff'"
                  [class.operator]="s.role === 'Operator'"
                >
                  {{ s.role === 'Rider' ? 'Rider' : s.role === 'Operator' ? 'All access' : 'Shop staff' }}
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
                <button class="link" (click)="openPassword(s)">{{ s.hasPassword ? 'Reset password' : 'Set password' }}</button>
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

      <!-- Set / reset password -->
      <div class="modal-backdrop" *ngIf="pwFor" (click)="closePassword()">
        <div class="modal" (click)="$event.stopPropagation()">
          <h3>{{ pwFor.hasPassword ? 'Reset password' : 'Set password' }}: {{ pwFor.name }}</h3>
          <ng-container *ngIf="!pwDone">
            <p class="modal-sub">They sign in with {{ showPhone(pwFor.phone) || 'their phone' }} and this temporary password, then choose their own. Resetting also signs them out of the ops app and unlocks the account.</p>
            <label class="field">
              <span>Temporary password</span>
              <div class="pw-row">
                <input [type]="showPw ? 'text' : 'password'" autocomplete="new-password" [(ngModel)]="pwValue" placeholder="At least 8 characters" />
                <button type="button" class="link" (click)="showPw = !showPw">{{ showPw ? 'Hide' : 'Show' }}</button>
                <button type="button" class="link" (click)="pwValue = newTemp(); showPw = true">Generate</button>
              </div>
            </label>
            <p class="err" *ngIf="pwError">{{ pwError }}</p>
            <div class="modal-actions">
              <button class="ghost" (click)="closePassword()" [disabled]="pwSaving">Cancel</button>
              <button class="primary" (click)="savePassword()" [disabled]="pwSaving || pwValue.length < 8">{{ pwSaving ? 'Saving…' : 'Save password' }}</button>
            </div>
          </ng-container>
          <ng-container *ngIf="pwDone">
            <p class="modal-sub">Done. Give {{ pwFor.name }} the password in person. It won't be shown again after you close this.</p>
            <div class="modal-actions"><button class="primary" (click)="closePassword()">Close</button></div>
          </ng-container>
        </div>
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

          <label class="field">
            <span>Phone <span class="req">*</span> <span class="muted">(this is their login)</span></span>
            <input
              type="tel"
              inputmode="numeric"
              placeholder="10-digit mobile, e.g. 9876543210"
              maxlength="10"
              [(ngModel)]="form.phone"
            />
          </label>

          <label class="field" *ngIf="!editing">
            <span>Temporary password <span class="req">*</span></span>
            <div class="pw-row">
              <input [type]="showPw ? 'text' : 'password'" autocomplete="new-password" [(ngModel)]="form.password" placeholder="At least 8 characters" />
              <button type="button" class="link" (click)="showPw = !showPw">{{ showPw ? 'Hide' : 'Show' }}</button>
              <button type="button" class="link" (click)="form.password = newTemp(); showPw = true">Generate</button>
            </div>
            <span class="muted small">Tell them in person. They choose their own password at first sign-in.</span>
          </label>

          <label class="field" *ngIf="!editing">
            <span>Email <span class="muted">(optional)</span></span>
            <input type="email" placeholder="name@example.com" [(ngModel)]="form.email" />
            <span class="muted small">Optional second way to sign in, with an emailed code. Can't be an email already used for a Pezvo customer or admin login.</span>
          </label>
          <label class="field" *ngIf="editing && form.email">
            <span>Email <span class="muted">(cannot be changed)</span></span>
            <input type="email" [ngModel]="form.email" disabled />
          </label>


          <label class="field">
            <span>Role <span class="req">*</span></span>
            <select [(ngModel)]="form.role">
              <option value="Rider">Rider: pickups and deliveries</option>
              <option value="FacilityStaff">Shop staff: shop work only</option>
              <option value="Operator">All access (super admin): every rider and shop screen</option>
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
  styles: [`.field span.small, .small { font-size: 12px; line-height: 1.4; text-transform: none; letter-spacing: normal; font-weight: 400; } .pw-row { display: flex; gap: 10px; align-items: center; } .pw-row input { flex: 1; } .pill.warn { background: rgba(245, 158, 11, 0.15); color: var(--warn-text); }`, 
    `
      .page { padding: 24px; max-width: 1100px; }
      .head { display: flex; justify-content: space-between; align-items: flex-start; gap: 16px; margin-bottom: 20px; }
      h1 { margin: 0 0 4px; font-size: 22px; font-weight: 700; color: var(--text); }
      .sub { color: var(--text-dim); margin: 0; font-size: 12px; }
      .card {
        background: var(--surface); border: 1px solid rgba(var(--line-rgb), 0.12);
        border-radius: 12px; overflow: hidden; margin-bottom: 20px;
      }
      .card > p { padding: 24px 16px; color: var(--text-dim); font-size: 13px; text-align: center; margin: 0; }
      button.primary {
        background: var(--success); color: var(--surface); border: none; border-radius: 8px;
        padding: 9px 16px; font-weight: 600; cursor: pointer; white-space: nowrap; font-size: 13px;
      }
      button.primary:hover:not(:disabled) { background: var(--success-strong); color: #fff; }
      button.primary:disabled { opacity: 0.5; cursor: default; }
      button.ghost {
        background: transparent; color: var(--text-soft); border: 1px solid rgba(var(--line-rgb), 0.22);
        border-radius: 8px; padding: 9px 16px; font-weight: 500; cursor: pointer; font-size: 13px;
      }
      button.ghost:hover:not(:disabled) { border-color: rgba(var(--accent-rgb), 0.35); color: var(--accent); }
      button.link { background: none; border: none; color: var(--accent); cursor: pointer; font-weight: 600; padding: 0; font-size: 13px; }
      button.link.danger { color: var(--danger-text); }
      .row-actions { display: flex; gap: 14px; }
      .ok { color: var(--success); font-size: 13px; }
      .err { color: var(--danger-text); font-size: 13px; }
      .banner { display: block; margin: 0 0 12px; }
      .tbl { width: 100%; border-collapse: collapse; font-size: 13px; }
      .tbl thead { background: rgba(var(--line-rgb), 0.05); }
      .tbl th {
        text-align: left; padding: 12px 16px; font-size: 10px; text-transform: uppercase;
        letter-spacing: 0.6px; color: var(--text-dim); font-weight: 600; border-bottom: 1px solid rgba(var(--line-rgb), 0.1);
      }
      .tbl td { text-align: left; padding: 13px 16px; color: var(--text-soft); border-bottom: 1px solid rgba(var(--line-rgb), 0.05); }
      .tbl tbody tr { transition: background 0.15s; }
      .tbl tbody tr:hover { background: rgba(var(--accent-rgb), 0.04); }
      .tbl tbody tr:last-child td { border-bottom: none; }
      .name { font-weight: 600; color: var(--text); }
      .muted { color: var(--text-dim); }
      .empty { text-align: center; }
      .pill { display: inline-block; padding: 3px 9px; border-radius: 10px; font-size: 11px; font-weight: 600; white-space: nowrap; }
      .pill.on { background: rgba(16, 185, 129, 0.15); color: var(--success); }
      .pill.off { background: rgba(var(--line-rgb), 0.15); color: var(--text-muted); }
      .pill.role.rider { background: rgba(var(--accent-rgb), 0.15); color: var(--accent); }
      .pill.role.facility { background: rgba(245, 158, 11, 0.15); color: var(--warn); }
      .pill.role.operator { background: rgba(139, 92, 246, 0.15); color: var(--purple-text); }

      .modal-backdrop {
        position: fixed; inset: 0; background: rgba(var(--overlay-rgb), 0.72);
        display: flex; align-items: center; justify-content: center; z-index: 100; backdrop-filter: blur(3px);
      }
      .modal {
        background: var(--surface); border: 1px solid rgba(var(--line-rgb), 0.18); border-radius: 14px;
        padding: 22px; width: 100%; max-width: 440px; color: var(--text);
      }
      .modal h3 { margin: 0 0 6px; font-size: 16px; font-weight: 600; color: var(--text); }
      .modal-sub { color: var(--text-dim); font-size: 12px; margin: 0 0 16px; line-height: 1.5; }
      .field {
        display: flex; flex-direction: column; font-size: 11px; color: var(--text-muted); gap: 6px;
        margin-bottom: 12px; text-transform: uppercase; letter-spacing: 0.5px; font-weight: 600;
      }
      .req { color: #ef4444; }
      input, select {
        padding: 9px 12px; background: var(--input-bg); border: 1px solid rgba(var(--line-rgb), 0.15);
        color: var(--text); border-radius: 8px; font-size: 13px; font-family: inherit; outline: none;
        text-transform: none; letter-spacing: normal; font-weight: 400;
      }
      input::placeholder { color: var(--text-dim); }
      input:focus, select:focus { border-color: var(--accent); }
      input:disabled { background: var(--surface); color: var(--text-dim); }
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
  showPw = false;

  pwFor: StaffMember | null = null;
  pwValue = '';
  pwSaving = false;
  pwError = '';
  pwDone = false;

  constructor(private svc: StaffService) {}

  ngOnInit(): void {
    this.load();
  }

  private blankForm(): StaffForm {
    return { name: '', email: '', phone: '', role: 'Rider', password: '' };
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

  newTemp(): string { return makeTempPassword(); }

  showPhone(phone: string): string {
    const d = tenDigits(phone);
    return d.length === 10 ? `${d.slice(0, 5)} ${d.slice(5)}` : phone;
  }

  openPassword(s: StaffMember): void {
    this.pwFor = s;
    this.pwValue = '';
    this.pwError = '';
    this.pwDone = false;
    this.showPw = false;
  }

  closePassword(): void {
    if (this.pwSaving) return;
    this.pwFor = null;
    this.pwValue = '';
  }

  savePassword(): void {
    if (!this.pwFor) return;
    this.pwSaving = true;
    this.pwError = '';
    this.svc.setPassword(this.pwFor.id, this.pwValue).subscribe({
      next: () => {
        this.pwSaving = false;
        this.pwDone = true;
        this.pwValue = '';
        this.load();
      },
      error: (e) => {
        this.pwSaving = false;
        this.pwError = e?.error?.message || 'Could not set the password.';
      },
    });
  }

  openAdd(): void {
    this.editing = null;
    this.showPw = false;
    this.form = this.blankForm();
    this.modalError = '';
    this.modalOpen = true;
  }

  openEdit(s: StaffMember): void {
    this.editing = s;
    this.form = { name: s.name, email: s.email || '', phone: tenDigits(s.phone), role: s.role, password: '' };
    this.modalError = '';
    this.modalOpen = true;
  }

  closeModal(): void {
    if (this.saving) return;
    this.modalOpen = false;
  }

  private validate(): string | null {
    if (!this.form.name.trim()) return 'Name is required.';
    const phone = this.form.phone.trim();
    if (!/^[6-9]\d{9}$/.test(phone)) {
      return 'Enter a valid 10-digit Indian mobile number. It is their login.';
    }
    if (!this.editing) {
      const email = this.form.email.trim();
      if (email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
        return 'Enter a valid email address, or leave it blank.';
      }
      if (this.form.password.length < 8) return 'Temporary password must be at least 8 characters.';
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
        email: this.form.email.trim() || null,
        phone: this.form.phone.trim(),
        role: this.form.role,
        password: this.form.password,
      })
      .subscribe({
        next: (created) => {
          this.saving = false;
          this.modalOpen = false;
          this.form.password = '';
          this.successMsg = `${created.name} can now sign in with ${this.showPhone(created.phone)} and the temporary password. Added as ${
            created.role === 'Rider'
              ? 'a rider'
              : created.role === 'Operator'
              ? 'an all-access login'
              : 'shop staff'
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
