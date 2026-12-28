import { Component, OnInit, signal, computed } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { HttpClient } from '@angular/common/http';
import { environment } from '../../../environments/environment';

interface RoleDef { name: string; isSystem: boolean; permissions: string[]; emails: string[]; }
interface Envelope<T> { success: boolean; message: string | null; data: T; }
interface UserRow { email: string; role: string; }

/**
 * Admin Users — a user-centric view of the RBAC data. Roles are stored as
 * "role → emails"; this screen flattens that to "email → role" so you can add,
 * re-role, or remove an admin by email without hand-editing role lists. It
 * reads/writes the same GET/PUT /api/admin/roles, so it stays the single
 * source of truth (no schema change).
 */
@Component({
  selector: 'app-users-page',
  standalone: true,
  imports: [CommonModule, FormsModule, RouterLink],
  template: `
    <div class="wrap">
      <nav aria-label="Users and roles" style="display:flex;gap:16px;margin:0 0 10px;font-size:13.5px;font-weight:600"><a routerLink="/users" aria-current="page" style="color:var(--text-strong);text-decoration:none;border-bottom:2px solid var(--accent);padding-bottom:2px">Admin users</a><a routerLink="/roles" style="color:var(--accent-text);text-decoration:none">Roles &amp; access</a></nav>
      <header class="head">
        <div>
          <h1>Users</h1>
          <p class="muted">People who can sign in to the admin portal. Each user has one role.</p>
        </div>
        <div class="status">
          @if (saving()) { <span class="muted small">Saving…</span> }
          @else if (saved()) { <span class="ok small">✓ Saved</span> }
        </div>
      </header>

      @if (error()) { <div class="err">{{ error() }}</div> }

      <!-- Add a user -->
      <div class="card add">
        <input class="in" type="email" placeholder="new.admin@email.com"
               [(ngModel)]="newEmail" (keyup.enter)="addUser()" />
        <select class="in sel" [(ngModel)]="newRole">
          @for (r of roles(); track r.name) { <option [value]="r.name">{{ r.name }}</option> }
        </select>
        <button class="btn" (click)="addUser()">Add user</button>
      </div>

      <!-- Users table -->
      <div class="card">
        @if (loading()) {
          <div class="muted pad">Loading…</div>
        } @else if (!users().length) {
          <div class="muted pad">No admin users yet — add one above.</div>
        } @else {
          <table class="tbl">
            <thead>
              <tr><th>Email</th><th>Role</th><th class="right">Actions</th></tr>
            </thead>
            <tbody>
              @for (u of users(); track u.email) {
                <tr>
                  <td class="email">{{ u.email }}</td>
                  <td>
                    <select class="in sel small"
                            [value]="u.role"
                            (change)="changeRole(u, $any($event.target).value)">
                      @for (r of roles(); track r.name) { <option [value]="r.name">{{ r.name }}</option> }
                    </select>
                  </td>
                  <td class="right">
                    <button class="link danger" (click)="removeUser(u)">Remove</button>
                  </td>
                </tr>
              }
            </tbody>
          </table>
        }
      </div>
      <p class="muted small foot">Tip: roles &amp; their permissions are managed under <b>Roles &amp; Access</b>.</p>
    </div>
  `,
  styles: [`
    .wrap { padding: 20px; max-width: 860px; color: var(--text-soft); }
    .head { display: flex; justify-content: space-between; align-items: flex-start; margin-bottom: 16px; }
    h1 { margin: 0 0 4px; font-size: 22px; color: var(--text); }
    .muted { color: var(--text-muted); }
    .small { font-size: 12.5px; }
    .ok { color: var(--success-text); }
    .err { background: rgba(239, 68, 68, 0.12); border: 1px solid rgba(239, 68, 68, 0.4); color: var(--danger-text); padding: 10px 12px; border-radius: 10px; margin-bottom: 14px; }
    .card { background: var(--surface); border: 1px solid var(--border); border-radius: 12px; margin-bottom: 14px; }
    .add { display: flex; gap: 10px; padding: 14px; align-items: center; flex-wrap: wrap; }
    .in { background: var(--input-bg); border: 1px solid var(--border-strong); color: var(--text); border-radius: 8px; padding: 9px 11px; font-size: 14px; }
    .in:focus { outline: none; border-color: #3b82f6; }
    .add .in[type=email] { flex: 1; min-width: 220px; }
    .sel { min-width: 150px; }
    .sel.small { min-width: 130px; padding: 6px 9px; font-size: 13px; }
    .btn { background: #3b82f6; color: #fff; border: none; border-radius: 8px; padding: 9px 16px; font-weight: 600; cursor: pointer; }
    .btn:hover { background: #2f6fe0; }
    .pad { padding: 18px; }
    .tbl { width: 100%; border-collapse: collapse; }
    .tbl th { text-align: left; font-size: 11.5px; text-transform: uppercase; letter-spacing: .04em; color: var(--text-dim); padding: 12px 14px; border-bottom: 1px solid var(--border); }
    .tbl td { padding: 11px 14px; border-bottom: 1px solid var(--card); font-size: 14px; }
    .tbl tr:last-child td { border-bottom: none; }
    .email { color: var(--text); font-weight: 500; }
    .right { text-align: right; }
    .link { background: none; border: none; cursor: pointer; font-weight: 600; font-size: 13px; }
    .link.danger { color: var(--danger-text); }
    .link.danger:hover { text-decoration: underline; }
    .foot { margin-top: 6px; }
  `],
})
export class UsersPageComponent implements OnInit {
  private readonly base = `${environment.apiBaseUrl}/api/admin`;

  roles = signal<RoleDef[]>([]);
  loading = signal(false);
  saving = signal(false);
  saved = signal(false);
  error = signal<string | null>(null);

  newEmail = '';
  newRole = '';

  /** Flatten role→emails into a sorted, de-duplicated email→role list. */
  users = computed<UserRow[]>(() => {
    const out: UserRow[] = [];
    const seen = new Set<string>();
    for (const r of this.roles()) {
      for (const em of r.emails) {
        const key = em.trim().toLowerCase();
        if (!key || seen.has(key)) continue;
        seen.add(key);
        out.push({ email: em.trim(), role: r.name });
      }
    }
    out.sort((a, b) => a.email.localeCompare(b.email));
    return out;
  });

  constructor(private http: HttpClient) {}

  ngOnInit(): void { this.reload(); }

  reload(): void {
    this.loading.set(true);
    this.http.get<Envelope<RoleDef[]>>(`${this.base}/roles`).subscribe({
      next: (r) => {
        this.loading.set(false);
        this.roles.set(r.data || []);
        if (!this.newRole && this.roles().length) {
          this.newRole = this.roles().find((x) => !x.isSystem)?.name || this.roles()[0].name;
        }
      },
      error: (e) => {
        this.loading.set(false);
        this.error.set(e?.error?.message || 'Failed to load users');
      },
    });
  }

  addUser(): void {
    const email = this.newEmail.trim().toLowerCase();
    this.error.set(null);
    if (!email) return;
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) { this.error.set('Enter a valid email address.'); return; }
    if (this.users().some((u) => u.email.toLowerCase() === email)) { this.error.set('That email already has admin access.'); return; }
    const role = this.roles().find((r) => r.name === this.newRole);
    if (!role) { this.error.set('Pick a role.'); return; }
    role.emails = [...role.emails, email];
    this.roles.set([...this.roles()]);
    this.newEmail = '';
    this.persist();
  }

  changeRole(u: UserRow, newRole: string): void {
    if (!newRole || newRole === u.role) return;
    this.error.set(null);
    for (const r of this.roles()) {
      r.emails = r.emails.filter((e) => e.trim().toLowerCase() !== u.email.toLowerCase());
    }
    const target = this.roles().find((r) => r.name === newRole);
    if (target) target.emails = [...target.emails, u.email];
    this.roles.set([...this.roles()]);
    this.persist();
  }

  removeUser(u: UserRow): void {
    if (!confirm(`Remove ${u.email} from admin access?`)) return;
    this.error.set(null);
    for (const r of this.roles()) {
      r.emails = r.emails.filter((e) => e.trim().toLowerCase() !== u.email.toLowerCase());
    }
    this.roles.set([...this.roles()]);
    this.persist();
  }

  private persist(): void {
    this.saving.set(true);
    this.saved.set(false);
    this.error.set(null);
    this.http.put<Envelope<RoleDef[]>>(`${this.base}/roles`, this.roles()).subscribe({
      next: (r) => {
        this.saving.set(false);
        this.saved.set(true);
        this.roles.set(r.data || []);
      },
      error: (e) => {
        this.saving.set(false);
        this.error.set(e?.error?.message || 'Failed to save. Reloading…');
        this.reload();
      },
    });
  }
}
