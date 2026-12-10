import { Component, OnInit } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import {
  ZonesService,
  ServiceZone,
  CreateZoneRequest,
  UpdateZoneRequest,
} from '../catalog/zones.service';

@Component({
  selector: 'app-zones-page',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="page">
      <h1>Service Zones</h1>
      <p class="sub">
        Pincodes and areas you currently serve. Customers can only book from an
        active pincode.
      </p>

      <!-- Add zone -->
      <div class="card">
        <h2>Add a service zone</h2>
        <div class="grid">
          <label>
            Name
            <input [(ngModel)]="form.name" placeholder="Union Square" />
          </label>
          <label>
            Pincode
            <input
              [(ngModel)]="form.pincode"
              (input)="form.pincode = digitsOnly(form.pincode)"
              maxlength="6"
              inputmode="numeric"
              placeholder="560001"
            />
          </label>
          <label>
            City
            <input [(ngModel)]="form.city" placeholder="Bengaluru" />
          </label>
          <label>
            Area (optional)
            <input [(ngModel)]="form.area" placeholder="Indiranagar" />
          </label>
          <label>
            Description (optional)
            <input [(ngModel)]="form.description" placeholder="Notes" />
          </label>
        </div>

        <div class="actions">
          <button class="primary" (click)="create()" [disabled]="saving">
            {{ saving ? 'Adding…' : 'Add zone' }}
          </button>
          <span class="ok" *ngIf="successMsg">{{ successMsg }}</span>
          <span class="err" *ngIf="errorMsg">{{ errorMsg }}</span>
        </div>
      </div>

      <!-- List -->
      <div class="card">
        <h2>All service zones</h2>
        <p *ngIf="loading">Loading…</p>
        <table *ngIf="!loading && zones.length" class="tbl">
          <thead>
            <tr>
              <th>Name</th>
              <th>Pincode</th>
              <th>City</th>
              <th>Area</th>
              <th>Status</th>
              <th></th>
            </tr>
          </thead>
          <tbody>
            <tr *ngFor="let z of zones">
              <td>{{ z.name }}</td>
              <td>{{ z.pincode }}</td>
              <td>{{ z.city }}</td>
              <td>{{ z.area || '—' }}</td>
              <td>
                <span class="pill" [class.on]="z.isActive" [class.off]="!z.isActive">
                  {{ z.isActive ? 'Active' : 'Inactive' }}
                </span>
              </td>
              <td class="row-actions">
                <button class="link" (click)="startEdit(z)">Edit</button>
                <button class="link" (click)="toggle(z)">
                  {{ z.isActive ? 'Deactivate' : 'Activate' }}
                </button>
                <button class="link" (click)="remove(z)">Delete</button>
              </td>
            </tr>
          </tbody>
        </table>
        <p *ngIf="!loading && !zones.length" class="muted">No service zones yet.</p>
      </div>

      <!-- Edit modal -->
      <div class="overlay" *ngIf="editing" (click)="cancelEdit()">
        <div class="modal" (click)="$event.stopPropagation()">
          <h2>Edit {{ editing.name }}</h2>
          <div class="grid">
            <label>
              Name
              <input [(ngModel)]="editForm.name" />
            </label>
            <label>
              Pincode
              <input
                [(ngModel)]="editForm.pincode"
                (input)="editForm.pincode = digitsOnly(editForm.pincode)"
                maxlength="6"
                inputmode="numeric"
              />
            </label>
            <label>
              City
              <input [(ngModel)]="editForm.city" />
            </label>
            <label>
              Area
              <input [(ngModel)]="editForm.area" />
            </label>
            <label>
              Description
              <input [(ngModel)]="editForm.description" />
            </label>
          </div>
          <div class="actions">
            <button class="primary" (click)="saveEdit()" [disabled]="editSaving">
              {{ editSaving ? 'Saving…' : 'Save changes' }}
            </button>
            <button class="link" (click)="cancelEdit()">Cancel</button>
            <span class="err" *ngIf="editErr">{{ editErr }}</span>
          </div>
        </div>
      </div>
    </div>
  `,
  styles: [
    `
      .page { padding: 24px; max-width: 1100px; }
      h1 { margin: 0 0 4px; font-size: 22px; }
      .sub { color: var(--text-muted); margin: 0 0 20px; }
      .card {
        background: #fff; border: 1px solid #e6e6e6; border-radius: 12px;
        padding: 20px; margin-bottom: 20px;
        /* Dark default text — global body colour is near-white for the shell. */
        color: #1f2937;
      }
      h2 { font-size: 15px; margin: 0 0 16px; }
      .grid {
        display: grid; grid-template-columns: repeat(3, 1fr);
        gap: 14px;
      }
      label { display: flex; flex-direction: column; font-size: 12px; color: #555; gap: 4px; }
      input, select {
        padding: 8px 10px; border: 1px solid #d4d4d4; border-radius: 8px; font-size: 14px;
      }
      .actions { margin-top: 16px; display: flex; align-items: center; gap: 12px; }
      button.primary {
        background: #044f60; color: #fff; border: none; border-radius: 8px;
        padding: 10px 18px; font-weight: 600; cursor: pointer;
      }
      button.primary:disabled { opacity: 0.6; cursor: default; }
      button.link { background: none; border: none; color: #044f60; cursor: pointer; font-weight: 600; }
      .ok { color: #1f6f43; font-size: 13px; }
      .err { color: #c0392b; font-size: 13px; }
      .tbl { width: 100%; border-collapse: collapse; font-size: 13px; }
      .tbl th, .tbl td { text-align: left; padding: 10px 8px; border-bottom: 1px solid #eee; }
      .muted { color: #6b7280; }
      .pill { padding: 2px 10px; border-radius: 999px; font-size: 11px; font-weight: 600; }
      .pill.on { background: #e6f4ec; color: #1f6f43; }
      .pill.off { background: #f0f0f0; color: #888; }
      .row-actions { display: flex; gap: 12px; white-space: nowrap; }
      .overlay {
        position: fixed; inset: 0; background: rgba(0,0,0,0.45);
        display: flex; align-items: center; justify-content: center; z-index: 50; padding: 20px;
      }
      .modal {
        background: #fff; border-radius: 12px; padding: 24px; width: 100%;
        color: #1f2937;
        max-width: 720px; max-height: 90vh; overflow: auto;
      }
      .modal h2 { margin: 0 0 16px; }
    `,
  ],
})
export class ZonesPageComponent implements OnInit {
  zones: ServiceZone[] = [];
  loading = true;
  saving = false;
  successMsg = '';
  errorMsg = '';

  form = this.blankForm();

  editing: ServiceZone | null = null;
  editForm: UpdateZoneRequest = {};
  editSaving = false;
  editErr = '';

  constructor(private svc: ZonesService) {}

  ngOnInit(): void {
    this.load();
  }

  digitsOnly(v: string | null | undefined): string {
    return (v || '').replace(/\D/g, '').slice(0, 6);
  }

  private blankForm(): {
    name: string;
    pincode: string;
    city: string;
    area: string;
    description: string;
  } {
    return { name: '', pincode: '', city: '', area: '', description: '' };
  }

  load(): void {
    this.loading = true;
    this.svc.list().subscribe({
      next: (rows) => {
        this.zones = rows;
        this.loading = false;
      },
      error: () => {
        this.loading = false;
      },
    });
  }

  create(): void {
    this.successMsg = '';
    this.errorMsg = '';
    const name = this.form.name.trim();
    const pincode = this.form.pincode.trim();
    const city = this.form.city.trim();
    if (!name) {
      this.errorMsg = 'Name is required.';
      return;
    }
    if (!/^\d{6}$/.test(pincode)) {
      this.errorMsg = 'Enter a valid 6-digit pincode.';
      return;
    }
    if (!city) {
      this.errorMsg = 'City is required.';
      return;
    }
    this.saving = true;
    const body: CreateZoneRequest = {
      name,
      pincode,
      city,
      area: this.form.area.trim() || null,
      description: this.form.description.trim() || null,
      assignedStoreId: null,
    };
    this.svc.create(body).subscribe({
      next: () => {
        this.saving = false;
        this.successMsg = `Zone ${name} added.`;
        this.form = this.blankForm();
        this.load();
      },
      error: (e) => {
        this.saving = false;
        this.errorMsg =
          e?.error?.message || e?.error?.error || 'Failed to add zone.';
      },
    });
  }

  toggle(z: ServiceZone): void {
    this.svc.update(z.id, { isActive: !z.isActive }).subscribe({
      next: (updated) => {
        z.isActive = updated.isActive;
      },
    });
  }

  remove(z: ServiceZone): void {
    if (
      !confirm(
        'Delete this service zone? Customers in this pincode will no longer be able to book.'
      )
    ) {
      return;
    }
    this.svc.delete(z.id).subscribe({
      next: () => {
        this.zones = this.zones.filter((x) => x.id !== z.id);
      },
    });
  }

  startEdit(z: ServiceZone): void {
    this.editErr = '';
    this.editing = z;
    this.editForm = {
      name: z.name,
      pincode: z.pincode,
      city: z.city,
      area: z.area,
      description: z.description,
    };
  }

  cancelEdit(): void {
    this.editing = null;
    this.editErr = '';
  }

  saveEdit(): void {
    if (!this.editing) return;
    this.editErr = '';
    const pincode = (this.editForm.pincode || '').trim();
    if (!/^\d{6}$/.test(pincode)) {
      this.editErr = 'Enter a valid 6-digit pincode.';
      return;
    }
    this.editSaving = true;
    const body: UpdateZoneRequest = {
      name: (this.editForm.name || '').trim(),
      pincode,
      city: (this.editForm.city || '').trim(),
      area: (this.editForm.area || '')?.toString().trim() || null,
      description: (this.editForm.description || '')?.toString().trim() || null,
    };
    this.svc.update(this.editing.id, body).subscribe({
      next: () => {
        this.editSaving = false;
        this.editing = null;
        this.load();
      },
      error: (e) => {
        this.editSaving = false;
        this.editErr =
          e?.error?.message || e?.error?.error || 'Failed to save changes.';
      },
    });
  }
}
