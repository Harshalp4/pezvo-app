import { Component, OnInit, signal, computed } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { HttpClient } from '@angular/common/http';
import { environment } from '../../../environments/environment';

interface Capability { key: string; label: string; danger: boolean; }
interface Area { name: string; icon: string; caps: Capability[]; }
/** opsRole: set on the ops app roles ("Operator" | "Rider" | "FacilityStaff"); they hold no emails. */
interface RoleDef { name: string; isSystem: boolean; permissions: string[]; emails: string[]; opsRole?: string | null; }
interface Envelope<T> { success: boolean; message: string | null; data: T; }

@Component({
  selector: 'app-roles-page',
  standalone: true,
  imports: [CommonModule, FormsModule, RouterLink],
  template: `
    <div class="page">
      <nav aria-label="Users and roles" style="display:flex;gap:16px;margin:0 0 10px;font-size:13.5px;font-weight:600"><a routerLink="/users" style="color:var(--accent-text);text-decoration:none">Admin users</a><a routerLink="/roles" aria-current="page" style="color:var(--text-strong);text-decoration:none;border-bottom:2px solid var(--accent);padding-bottom:2px">Roles &amp; access</a></nav>
      <h1>Roles &amp; Access</h1>
      <p class="sub">Define what each role can see and do. Assign a role to a teammate’s email in
        <code>AdminAuth:RoleEmails</code> config; they sign in with an email code.</p>

      @if (error(); as e) { <div class="alert err">{{ e }}</div> }
      @if (saved()) { <div class="alert ok">Saved ✓</div> }

      <div class="rbac">
        <!-- roles list -->
        <div class="roles card">
          <div class="rh">
            <b>ROLES</b>
            <button class="addbtn" (click)="addRole()">+ New role</button>
          </div>
          @for (r of roles(); track r.name) {
            <div class="role" [class.on]="r.name === selected()?.name" (click)="select(r)">
              <span class="nm">
                {{ r.name === 'Admin' ? '👑' : r.opsRole ? '📱' : '📋' }} {{ r.name }}
                @if (r.isSystem) { <span class="tagr sys">System</span> }
                @if (r.opsRole) { <span class="tagr sys">Ops app</span> }
              </span>
              <span class="cnt">{{ r.isSystem ? 'all' : (r.permissions.length + ' caps') }}</span>
            </div>
          }
          @if (loading()) { <div class="muted small">Loading…</div> }
        </div>

        <!-- permission matrix -->
        <div class="perms card">
          @if (selected(); as role) {
            <div class="ph">
              <b>{{ role.name === 'Admin' ? '👑' : '📋' }} {{ role.name }} — permissions</b>
              <div class="ph-actions">
                @if (!role.isSystem && role.name !== 'Telecaller' && !role.opsRole) {
                  <button class="del" (click)="removeRole(role)">Delete role</button>
                }
                <button class="save" [disabled]="role.isSystem || saving()" (click)="save()">
                  {{ saving() ? 'Saving…' : 'Save changes' }}
                </button>
              </div>
            </div>

            @if (role.opsRole) {
              <div class="sysnote">📱 Applies to every ops app login of this type
                ({{ role.opsRole === 'Operator' ? 'shop operators' : role.opsRole === 'Rider' ? 'riders' : 'facility staff' }}).
                Only the ops app actions matter here, e.g. <b>Alarms &amp; test orders</b>. Changes apply without signing in again.</div>
            }
            <!-- Who is in this role (email assignments, stored in DB) -->
            @if (!role.opsRole) {
            <div class="parea emails">
              <div class="pa-top"><span class="ic">✉️</span><b>People in this role</b></div>
              <div class="chips">
                @for (em of role.emails; track em) {
                  <span class="chip-email">{{ em }}
                    <button class="x" (click)="removeEmail(role, em)" title="Remove">×</button>
                  </span>
                }
                @if (!role.emails.length) { <span class="muted small">No one assigned yet.</span> }
              </div>
              <div class="addrow">
                <input type="email" placeholder="teammate@email.com" [(ngModel)]="newEmail"
                       (keyup.enter)="addEmail(role)" />
                <button class="addbtn" (click)="addEmail(role)">Add</button>
              </div>
              <p class="muted small" style="margin:6px 0 0">They sign in with this email + a one-time code. Save to apply.</p>
            </div>
            }

            @if (role.isSystem) {
              <div class="sysnote">👑 Admin always has full access. You can still manage who’s in it above.</div>
            }

            @for (area of catalog(); track area.name) {
              <div class="parea">
                <div class="pa-top"><span class="ic">{{ area.icon }}</span><b>{{ area.name }}</b></div>
                <div class="caps">
                  @for (c of area.caps; track c.key) {
                    <label class="cap"
                           [class.on]="isOn(role, c.key)"
                           [class.danger]="c.danger"
                           [class.disabled]="role.isSystem">
                      <input type="checkbox"
                             [checked]="isOn(role, c.key)"
                             [disabled]="role.isSystem"
                             (change)="toggle(role, c.key)" />
                      {{ c.label }}
                    </label>
                  }
                </div>
              </div>
            }
          } @else {
            <div class="muted" style="padding:24px">Select a role to edit its permissions.</div>
          }
        </div>
      </div>
    </div>
  `,
  styles: [`
    .page { padding: 24px; max-width: 1080px; color: var(--text); }
    h1 { margin: 0 0 4px; font-size: 22px; color: var(--text); }
    .sub { color: var(--text-muted); font-size: 13px; margin: 0 0 18px; }
    .sub code { background: var(--card); border: 1px solid var(--border); border-radius: 6px; padding: 1px 6px; color: var(--info-text); font-size: 12px; }
    .alert { border-radius: 8px; padding: 8px 12px; font-size: 13px; margin-bottom: 14px; }
    .alert.err { background: rgba(239,68,68,.12); border: 1px solid rgba(239,68,68,.3); color: var(--danger-text); }
    .alert.ok { background: rgba(46,158,107,.14); border: 1px solid rgba(46,158,107,.35); color: var(--success-text); }
    .rbac { display: grid; grid-template-columns: 240px 1fr; gap: 18px; align-items: start; }
    .card { background: var(--surface); border: 1px solid var(--border); border-radius: 12px; }
    .roles { padding: 10px; }
    .rh { display: flex; justify-content: space-between; align-items: center; padding: 4px 6px 10px; }
    .rh b { font-size: 12px; color: var(--text-muted); letter-spacing: .08em; }
    .addbtn { font-size: 11px; font-weight: 700; color: var(--info-text); background: none; border: 1px dashed var(--border-strong); border-radius: 7px; padding: 4px 8px; cursor: pointer; }
    .role { display: flex; justify-content: space-between; align-items: center; padding: 9px 10px; border-radius: 8px; font-size: 13px; cursor: pointer; margin-bottom: 3px; color: var(--text-soft); }
    .role:hover { background: var(--input-bg); }
    .role.on { background: var(--card); outline: 1px solid var(--border-strong); color: #fff; }
    .role .nm { font-weight: 700; display: flex; align-items: center; gap: 7px; }
    .role .cnt { font-size: 11px; color: var(--text-muted); }
    .tagr { font-size: 9px; font-weight: 800; padding: 1px 6px; border-radius: 5px; text-transform: uppercase; background: rgba(var(--line-rgb), .16); color: var(--text-muted); }
    .perms { }
    .ph { display: flex; justify-content: space-between; align-items: center; padding: 13px 16px; border-bottom: 1px solid var(--border); }
    .ph b { font-size: 14px; color: var(--text); }
    .ph-actions { display: flex; gap: 8px; align-items: center; }
    .save { font-size: 12px; font-weight: 800; color: #062; background: #35c07e; border: none; border-radius: 7px; padding: 7px 14px; cursor: pointer; }
    .save:disabled { opacity: .5; cursor: default; }
    .del { font-size: 12px; font-weight: 700; color: var(--danger-text); background: rgba(239,68,68,.12); border: 1px solid rgba(239,68,68,.3); border-radius: 7px; padding: 7px 12px; cursor: pointer; }
    .sysnote { padding: 14px 16px; font-size: 13px; color: var(--text-muted); }
    .parea { padding: 12px 16px; border-bottom: 1px solid var(--card); }
    .parea:last-child { border-bottom: none; }
    .pa-top { display: flex; align-items: center; gap: 9px; margin-bottom: 9px; }
    .pa-top .ic { width: 24px; height: 24px; border-radius: 7px; background: var(--card); display: grid; place-items: center; font-size: 13px; }
    .pa-top b { font-size: 13px; color: var(--text); }
    .caps { display: flex; flex-wrap: wrap; gap: 8px; padding-left: 33px; }
    .cap { display: flex; align-items: center; gap: 7px; font-size: 12px; color: var(--text-soft); background: var(--input-bg); border: 1px solid var(--border); border-radius: 7px; padding: 6px 10px; cursor: pointer; user-select: none; }
    .cap input { accent-color: #2e9e6b; }
    .cap.on { border-color: #2e9e6b; color: var(--text); }
    .cap.danger.on { border-color: #ef4444; color: var(--text); }
    .cap.danger.on input { accent-color: #ef4444; }
    .cap.disabled { opacity: .55; cursor: default; }
    .muted { color: var(--text-muted); } .small { font-size: 12px; }
    .emails { background: var(--input-bg); }
    .chips { display: flex; flex-wrap: wrap; gap: 7px; padding-left: 33px; }
    .chip-email { display: inline-flex; align-items: center; gap: 6px; font-size: 12px; color: var(--text); background: var(--input-bg); border: 1px solid var(--border-strong); border-radius: 999px; padding: 4px 6px 4px 11px; }
    .chip-email .x { background: none; border: none; color: var(--text-muted); font-size: 15px; line-height: 1; cursor: pointer; padding: 0 2px; }
    .chip-email .x:hover { color: var(--danger-text); }
    .addrow { display: flex; gap: 8px; padding-left: 33px; margin-top: 10px; }
    .addrow input { flex: 1; max-width: 320px; background: var(--input-bg); border: 1px solid var(--border); border-radius: 8px; padding: 7px 10px; color: var(--text); font-size: 13px; }
  `],
})
export class RolesPageComponent implements OnInit {
  private readonly base = `${environment.apiBaseUrl}/api/admin`;

  catalog = signal<Area[]>([]);
  roles = signal<RoleDef[]>([]);
  selected = signal<RoleDef | null>(null);
  loading = signal(false);
  saving = signal(false);
  saved = signal(false);
  error = signal<string | null>(null);
  newEmail = '';

  constructor(private http: HttpClient) {}

  addEmail(role: RoleDef): void {
    const email = (this.newEmail || '').trim().toLowerCase();
    if (!email || !email.includes('@')) { this.error.set('Enter a valid email'); return; }
    this.error.set(null);
    this.saved.set(false);
    if (!role.emails.includes(email)) role.emails = [...role.emails, email];
    this.newEmail = '';
    this.roles.set([...this.roles()]);
  }

  removeEmail(role: RoleDef, email: string): void {
    this.saved.set(false);
    role.emails = role.emails.filter((e) => e !== email);
    this.roles.set([...this.roles()]);
  }

  ngOnInit(): void {
    this.loading.set(true);
    this.http.get<Envelope<Area[]>>(`${this.base}/permissions/catalog`).subscribe({
      next: (r) => this.catalog.set(r.data || []),
      error: () => {},
    });
    this.reload();
  }

  reload(): void {
    this.loading.set(true);
    this.http.get<Envelope<RoleDef[]>>(`${this.base}/roles`).subscribe({
      next: (r) => {
        this.loading.set(false);
        this.roles.set(r.data || []);
        // keep selection if possible, else pick a non-system role or the first.
        const cur = this.selected()?.name;
        const found = this.roles().find((x) => x.name === cur);
        this.select(found || this.roles().find((x) => !x.isSystem) || this.roles()[0] || null);
      },
      error: (e) => {
        this.loading.set(false);
        this.error.set(e?.error?.message || 'Failed to load roles');
      },
    });
  }

  select(r: RoleDef | null): void {
    this.saved.set(false);
    this.error.set(null);
    this.selected.set(r);
  }

  isOn(role: RoleDef, key: string): boolean {
    return role.isSystem || role.permissions.includes(key);
  }

  toggle(role: RoleDef, key: string): void {
    if (role.isSystem) return;
    this.saved.set(false);
    const has = role.permissions.includes(key);
    role.permissions = has
      ? role.permissions.filter((k) => k !== key)
      : [...role.permissions, key];
    // trigger change detection on the signal
    this.roles.set([...this.roles()]);
  }

  addRole(): void {
    const name = (prompt('New role name (e.g. Manager)') || '').trim();
    if (!name) return;
    if (this.roles().some((r) => r.name.toLowerCase() === name.toLowerCase())) {
      this.error.set('A role with that name already exists.');
      return;
    }
    const r: RoleDef = { name, isSystem: false, permissions: [], emails: [] };
    this.roles.set([...this.roles(), r]);
    this.select(r);
  }

  removeRole(role: RoleDef): void {
    if (role.isSystem) return;
    if (!confirm(`Delete the "${role.name}" role?`)) return;
    this.roles.set(this.roles().filter((r) => r.name !== role.name));
    this.select(this.roles().find((r) => !r.isSystem) || this.roles()[0] || null);
    this.save();
  }

  save(): void {
    this.saving.set(true);
    this.error.set(null);
    // Send ALL roles (including Admin) so email assignments persist; the backend
    // keeps Admin's emails but forces its permissions to full-access.
    const payload = this.roles();
    this.http.put<Envelope<RoleDef[]>>(`${this.base}/roles`, payload).subscribe({
      next: (r) => {
        this.saving.set(false);
        this.saved.set(true);
        this.roles.set(r.data || []);
        const cur = this.selected()?.name;
        this.select(this.roles().find((x) => x.name === cur) || this.selected());
      },
      error: (e) => {
        this.saving.set(false);
        this.error.set(e?.error?.message || 'Failed to save roles');
      },
    });
  }
}
