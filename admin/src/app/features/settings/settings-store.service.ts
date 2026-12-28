import { Injectable, computed, signal } from '@angular/core';
import { Observable, map, of, tap } from 'rxjs';
import { PermissionsService } from '../../core/permissions.service';
import { SettingsService, ConfigMap } from './settings.service';
import {
  ALARMS_SECTION, ALL_FIELDS, CATEGORIES, Category, Field, SECRET_FIELDS, SECTION_BY_ID, SECTION_OF_KEY,
  Section, normalise, validate,
} from './settings-schema';

/**
 * The values behind every Settings page. Kept app-wide so moving between
 * settings categories (or searching) keeps unsaved edits; the save bar lists
 * them all and saves only the keys that changed.
 */
@Injectable({ providedIn: 'root' })
export class SettingsStore {
  /** Values as shown in the form (ngModel writes straight in). */
  model: Record<string, string> = {};
  /** Values as last loaded / saved. */
  saved: Record<string, string> = {};
  secretModel: Record<string, string> = {};
  secretStatus: Record<string, string> = {};

  readonly loaded = signal(false);
  readonly loadFailed = signal(false);
  readonly saving = signal(false);
  readonly savedMsg = signal('');
  readonly errorMsg = signal('');
  /** Bumped on every edit so computed values recompute. */
  readonly rev = signal(0);

  constructor(private svc: SettingsService, private perms: PermissionsService) {}

  /** Full settings access; without it only the Alarms & test orders card (alarms.settings). */
  full(): boolean { return this.perms.has('settings.manage'); }
  sectionAllowed(s: Section | string): boolean {
    const id = typeof s === 'string' ? s : s.id;
    return this.full() || (id === ALARMS_SECTION && this.perms.has('alarms.settings'));
  }
  keyAllowed(key: string): boolean {
    const s = SECTION_OF_KEY.get(key);
    return !!s && this.sectionAllowed(s);
  }
  /** Cards of a category this person may open, in page order. */
  sectionsOf(c: Category): Section[] {
    return c.sections.map((id) => SECTION_BY_ID.get(id)!).filter((s) => s && this.sectionAllowed(s));
  }
  categoriesShown(): Category[] {
    return CATEGORIES.filter((c) => this.sectionsOf(c).length > 0);
  }

  /** Load once; reload only when nothing is waiting to be saved. */
  load(force = false): Observable<boolean> {
    if (this.loaded() && (!force || this.dirtyCount() > 0)) return of(true);
    return this.svc.get().pipe(
      tap({
        next: (cfg) => this.apply(cfg),
        error: () => { this.loadFailed.set(true); this.apply({}); },
      }),
      map(() => true),
    );
  }

  private apply(cfg: ConfigMap): void {
    const m: Record<string, string> = {};
    for (const f of ALL_FIELDS) m[f.key] = normalise(f, cfg[f.key]);
    // Golden hour was "on unless explicitly false"; keep that meaning.
    const gh = (cfg['golden_hour_enabled'] ?? '').trim().toLowerCase();
    m['golden_hour_enabled'] = gh === 'false' ? 'false' : 'true';
    for (const f of SECRET_FIELDS) {
      this.secretStatus[f.key] = cfg[f.key] ?? '';
      this.secretModel[f.key] = '';
    }
    this.model = m;
    this.saved = { ...m };
    this.loaded.set(true);
    this.touch();
  }

  touch(): void {
    this.rev.update((v) => v + 1);
    if (this.savedMsg()) this.savedMsg.set('');
  }

  set(key: string, value: string): void {
    this.model[key] = value;
    this.touch();
  }

  bool(key: string): boolean { return this.model[key] === 'true'; }
  isOff(f: Field): boolean { return !!f.dependsOn && !this.bool(f.dependsOn); }
  isChanged(f: Field): boolean {
    if (f.secret) return !!(this.secretModel[f.key] || '').trim();
    return `${this.model[f.key] ?? ''}` !== `${this.saved[f.key] ?? ''}`;
  }

  /** Every changed field this person may save, in page order. */
  readonly dirtyFields = computed<Field[]>(() => {
    this.rev();
    return [...ALL_FIELDS, ...SECRET_FIELDS].filter((f) => this.keyAllowed(f.key) && this.isChanged(f));
  });
  readonly dirtyCount = computed(() => this.dirtyFields().length);

  sectionDirty(s: Section): boolean {
    this.rev();
    if (s.special === 'secrets') return SECRET_FIELDS.some((f) => this.isChanged(f));
    return s.groups.some((g) => g.fields.some((f) => this.isChanged(f)));
  }

  discard(): void {
    this.model = { ...this.saved };
    for (const f of SECRET_FIELDS) this.secretModel[f.key] = '';
    this.errorMsg.set('');
    this.touch();
  }

  /**
   * Check, then save the changed keys through PATCH /api/admin/config.
   * Returns the key to show when a check fails.
   */
  save(): Observable<{ ok: boolean; badKey?: string }> {
    this.savedMsg.set('');
    this.errorMsg.set('');
    const dirty = this.dirtyFields();
    if (dirty.length === 0) return of({ ok: true });
    const keys = new Set(dirty.map((f) => f.key));
    const bad = validate(this.model, (k) => keys.has(k));
    if (bad) {
      this.errorMsg.set(bad.msg);
      return of({ ok: false, badKey: bad.key });
    }
    const updates: ConfigMap = {};
    for (const f of dirty) {
      if (f.secret) { updates[f.key] = (this.secretModel[f.key] || '').trim(); continue; }
      let v = `${this.model[f.key] ?? ''}`.trim();
      if (f.key === 'festive_banner_code') v = v.toUpperCase();
      updates[f.key] = v;
    }
    this.saving.set(true);
    return new Observable((sub) => {
      this.svc.save(updates).subscribe({
        next: (cfg) => {
          this.saving.set(false);
          for (const f of dirty) {
            if (f.secret) {
              this.secretStatus[f.key] = cfg[f.key] ?? this.secretStatus[f.key] ?? '';
              this.secretModel[f.key] = '';
            } else {
              this.model[f.key] = updates[f.key];
              this.saved[f.key] = updates[f.key];
            }
          }
          // Server tidies test phone numbers (last 10 digits).
          if (keys.has('test_phone_numbers') && cfg['test_phone_numbers'] != null) {
            this.model['test_phone_numbers'] = cfg['test_phone_numbers'];
            this.saved['test_phone_numbers'] = cfg['test_phone_numbers'];
          }
          this.touch();
          this.savedMsg.set('Saved. New orders use these settings now.');
          sub.next({ ok: true });
          sub.complete();
        },
        error: (e) => {
          this.saving.set(false);
          this.errorMsg.set(e?.error?.message || 'Could not save. Check your connection and try again.');
          sub.next({ ok: false });
          sub.complete();
        },
      });
    });
  }
}
