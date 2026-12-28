import { Component, Input } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { Field, Section, WHERE_CLASS, Where, display, normalise } from './settings-schema';
import { SettingsStore } from './settings-store.service';

/**
 * One setting: label, help, where it shows, the control, its default and a
 * Reset link. Used on category pages and in search results, so a setting
 * edits the same way wherever it is found.
 */
@Component({
  selector: 'app-setting-row',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="row" [class.off]="store.isOff(f)" [class.changed]="store.isChanged(f)">
      <div class="txt">
        <span class="lblline">
          <label class="lbl" [attr.for]="f.key">{{ f.label }}</label>
          <span class="tag" *ngIf="store.isChanged(f)">Unsaved</span>
        </span>
        <span class="hint" *ngIf="f.hint" [id]="f.key + '-hint'">{{ f.hint }}</span>
        <span class="meta">
          <span class="where-l">Shows in</span>
          <span *ngFor="let w of where()" class="chip" [ngClass]="whereClass(w)">{{ w }}</span>
          <ng-container *ngIf="!f.secret">
            <span class="def" [title]="'Default: ' + defText()">Default {{ defShort() }}</span>
            <button type="button" class="reset" *ngIf="!isDefault()" (click)="reset()"
              [attr.aria-label]="'Reset ' + f.label + ' to default'">Reset</button>
          </ng-container>
        </span>
      </div>

      <label class="switch" *ngIf="f.type === 'bool'; else ctl">
        <input type="checkbox" role="switch" [id]="f.key" [checked]="store.bool(f.key)"
          [attr.aria-describedby]="f.hint ? f.key + '-hint' : null"
          (change)="store.set(f.key, $any($event.target).checked ? 'true' : 'false')" />
        <span class="track"><span class="knob"></span></span>
        <span class="state">{{ store.bool(f.key) ? 'On' : 'Off' }}</span>
      </label>

      <ng-template #ctl>
        <div class="ctl" [class.wide]="f.wide || f.type === 'textarea' || f.secret">
          <input *ngIf="f.secret" [id]="f.key" type="password" autocomplete="off"
            [placeholder]="store.secretStatus[f.key] ? 'Saved (' + store.secretStatus[f.key] + ') — paste a new key to replace' : 'Not set — paste a key to enable'"
            [ngModel]="store.secretModel[f.key]" (ngModelChange)="setSecret($event)" />
          <ng-container *ngIf="!f.secret">
            <select *ngIf="f.type === 'select'" [id]="f.key" [ngModel]="store.model[f.key]" (ngModelChange)="set($event)"
              [disabled]="store.isOff(f)" [attr.aria-describedby]="f.hint ? f.key + '-hint' : null">
              <option *ngFor="let o of f.options" [value]="o[0]">{{ o[1] }}</option>
            </select>
            <textarea *ngIf="f.type === 'textarea'" [id]="f.key" [rows]="f.rows || 3" [attr.maxlength]="f.maxlength || null"
              [ngModel]="store.model[f.key]" (ngModelChange)="set($event)" [disabled]="store.isOff(f)"
              [attr.aria-describedby]="f.hint ? f.key + '-hint' : null"></textarea>
            <input *ngIf="f.type !== 'select' && f.type !== 'textarea'" [id]="f.key"
              [type]="f.type === 'date' ? 'date' : (f.type === 'text' ? 'text' : 'number')"
              [attr.maxlength]="f.maxlength || null" [ngModel]="store.model[f.key]" (ngModelChange)="set($event)"
              [disabled]="store.isOff(f)" [attr.aria-describedby]="f.hint ? f.key + '-hint' : null" />
            <span class="unit" *ngIf="f.unit">{{ f.unit }}</span>
          </ng-container>
        </div>
      </ng-template>
    </div>
  `,
  styles: [`
    :host { display: block; }
    .row { display: grid; grid-template-columns: minmax(0, 1fr) auto; gap: 8px 20px; align-items: center; padding: 12px 0; border-bottom: 1px dashed rgba(var(--line-rgb), .25); }
    :host(:last-child) .row { border-bottom: 0; }
    .row.off .txt, .row.off .ctl { opacity: .5; }
    .row.changed { box-shadow: inset 3px 0 0 var(--warn); padding-left: 10px; }
    .txt { display: flex; flex-direction: column; gap: 3px; min-width: 0; }
    .lblline { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
    .lbl { font-size: 14px; font-weight: 600; color: var(--text-strong); }
    .tag { font-size: 11px; font-weight: 700; padding: 1px 7px; border-radius: 999px; background: rgba(245, 158, 11, .16); color: var(--warn-text); border: 1px solid rgba(245, 158, 11, .4); }
    .hint { font-size: 12.5px; color: var(--text-muted); line-height: 1.45; }
    .meta { display: flex; flex-wrap: wrap; align-items: center; gap: 4px 6px; margin-top: 2px; }
    .where-l { font-size: 11px; color: var(--text-dim); font-weight: 600; }
    .chip { display: inline-flex; align-items: center; height: 18px; padding: 0 7px; border-radius: 999px; font-size: 11px; font-weight: 600; border: 1px solid transparent; }
    .w-cust { background: rgba(41, 182, 196, .14); color: var(--accent-text); border-color: rgba(41, 182, 196, .35); }
    .w-ops { background: rgba(245, 158, 11, .14); color: var(--warn-text); border-color: rgba(245, 158, 11, .35); }
    .w-web { background: rgba(168, 85, 247, .14); color: var(--purple-text); border-color: rgba(168, 85, 247, .35); }
    .w-bill { background: rgba(16, 185, 129, .14); color: var(--success-text); border-color: rgba(16, 185, 129, .35); }
    .w-admin { background: rgba(var(--line-rgb), .14); color: var(--text-soft); border-color: rgba(var(--line-rgb), .35); }
    .def { font-size: 11.5px; color: var(--text-dim); margin-left: 6px; max-width: 260px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .reset { border: 0; background: none; padding: 2px 4px; font: inherit; font-size: 11.5px; font-weight: 600; color: var(--accent-text); cursor: pointer; text-decoration: underline; min-height: 24px; }
    .ctl { display: flex; align-items: center; gap: 8px; justify-self: end; }
    .ctl.wide { grid-column: 1 / -1; justify-self: stretch; }
    .ctl input, .ctl select, .ctl textarea { padding: 9px 11px; border: 1px solid var(--border-strong); border-radius: 8px; font: inherit; font-size: 14px; color: var(--text); background: var(--input-bg); }
    .ctl input[type=number] { width: 110px; text-align: right; }
    .ctl input[type=text], .ctl input[type=date] { width: 240px; }
    .ctl select { width: 320px; max-width: 100%; }
    .ctl.wide input, .ctl.wide textarea { width: 100%; max-width: 640px; }
    .ctl textarea { resize: vertical; }
    .unit { font-size: 13px; color: var(--text-muted); white-space: nowrap; min-width: 100px; }
    .ctl.wide .unit { min-width: 0; }
    .switch { display: inline-flex; align-items: center; gap: 10px; cursor: pointer; justify-self: end; min-height: 44px; position: relative; }
    .switch input { position: absolute; opacity: 0; width: 1px; height: 1px; }
    .track { width: 44px; height: 26px; border-radius: 13px; background: rgba(var(--line-rgb), .45); position: relative; transition: background .15s; }
    .knob { position: absolute; top: 3px; left: 3px; width: 20px; height: 20px; border-radius: 50%; background: #fff; box-shadow: 0 1px 3px rgba(0,0,0,.25); transition: transform .15s; }
    .switch input:checked + .track { background: var(--accent-strong); }
    .switch input:checked + .track .knob { transform: translateX(18px); }
    .switch input:focus-visible + .track { outline: 3px solid var(--accent); outline-offset: 2px; }
    .state { font-size: 13px; font-weight: 600; width: 26px; color: var(--text-muted); }
    input:focus-visible, select:focus-visible, textarea:focus-visible, .reset:focus-visible { outline: 3px solid var(--accent); outline-offset: 1px; }
    @media (max-width: 860px) {
      .row { grid-template-columns: 1fr; }
      .ctl, .switch { justify-self: start; }
      .ctl input[type=text] { width: 100%; }
    }
    @media (prefers-reduced-motion: reduce) { .track, .knob { transition: none; } }
  `],
})
export class SettingRowComponent {
  @Input({ required: true }) f!: Field;
  /** The card it belongs to (for "Shows in" when the field has none). */
  @Input({ required: true }) section!: Section;

  constructor(public store: SettingsStore) {}

  where(): Where[] { return this.f.shows ?? this.section.shows; }
  whereClass(w: Where): string { return WHERE_CLASS[w]; }

  defText(): string { return display(this.f, normalise(this.f, this.f.def)); }
  defShort(): string {
    const t = this.defText().replace(/\s+/g, ' ');
    return t.length > 40 ? t.slice(0, 38) + '…' : t;
  }
  isDefault(): boolean { return `${this.store.model[this.f.key] ?? ''}` === normalise(this.f, this.f.def); }
  reset(): void { this.store.set(this.f.key, normalise(this.f, this.f.def)); }

  set(v: unknown): void { this.store.set(this.f.key, v == null ? '' : String(v)); }
  setSecret(v: string): void {
    this.store.secretModel[this.f.key] = v ?? '';
    this.store.touch();
  }
}
