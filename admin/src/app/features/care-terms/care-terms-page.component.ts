import { Component, OnInit } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { SettingsService, ConfigMap } from '../settings/settings.service';

interface CareTermsModel {
  version: string;
  title: string;
  text: string;
}

interface PreviewLine {
  heading: string;
  body: string;
}

const DEFAULT_CARE_TERMS_TEXT = `Cleaning risk: Some fabrics may shrink, bleed or change texture. We take reasonable care but cannot guarantee against inherent risks.
Delicate & special items: Silk, wool, leather, embellished, beaded and wedding wear are cleaned at the owner's risk.
Pre-existing damage & stains: Existing damage may worsen and some stains are permanent.
Pockets & valuables: Please empty pockets; we are not responsible for items left inside.
Count & price at pickup: The final item count and price are confirmed by the rider at pickup.
Turnaround & unclaimed items: Timelines are estimates; unclaimed items may be disposed of after 30 days.
This is a sample — replace with your legal-approved wording.`;

@Component({
  selector: 'app-care-terms-page',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="page">
      <h1>Care Terms</h1>
      <p class="sub">
        Edit the versioned Care &amp; Service Terms customers accept before an
        order. Changes here update the terms shown across the app.
      </p>

      <p *ngIf="loading">Loading…</p>

      <div class="layout" *ngIf="!loading">
        <!-- Config -->
        <div class="card config">
          <div class="grid">
            <label>
              Version
              <input class="small" [(ngModel)]="model.version" />
            </label>
            <div class="warn">
              ⚠️ Bumping the version re-prompts EVERY customer to re-accept at
              their next order. Only change it when the terms actually change.
            </div>
          </div>

          <label class="block">
            Title
            <input [(ngModel)]="model.title" placeholder="Care & Service Terms" />
          </label>

          <label class="block">
            Body
            <textarea
              rows="12"
              [(ngModel)]="model.text"
              placeholder="One point per line. Text before a colon becomes a heading."
            ></textarea>
            <span class="muted">
              One point per line. If a line has a colon, the part before it is
              shown in bold as a heading.
            </span>
          </label>

          <div class="actions">
            <button class="primary" (click)="save()" [disabled]="saving">
              {{ saving ? 'Saving…' : 'Save' }}
            </button>
            <span class="ok" *ngIf="successMsg">{{ successMsg }}</span>
            <span class="err" *ngIf="errorMsg">{{ errorMsg }}</span>
          </div>
        </div>

        <!-- Live preview -->
        <div class="preview-col">
          <div class="card">
            <h2>Live preview</h2>
            <div class="preview">
              <div class="p-title">{{ model.title || 'Care & Service Terms' }}</div>
              <span class="p-version">v{{ model.version || '1' }}</span>
              <ul class="p-list">
                <li *ngFor="let line of previewLines">
                  <strong *ngIf="line.heading">{{ line.heading }}</strong>
                  <span *ngIf="line.heading && line.body"> </span>{{ line.body }}
                </li>
              </ul>
            </div>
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
        background: #fff; color: #1f2937; border: 1px solid #e6e6e6; border-radius: 12px;
        padding: 20px; margin-bottom: 20px;
      }
      h2 { font-size: 15px; margin: 0 0 16px; }
      .layout { display: grid; grid-template-columns: 1fr 340px; gap: 20px; align-items: start; }
      @media (max-width: 900px) { .layout { grid-template-columns: 1fr; } }
      .grid {
        display: grid; grid-template-columns: 140px 1fr; gap: 14px;
        margin-bottom: 16px; align-items: start;
      }
      label { display: flex; flex-direction: column; font-size: 12px; color: #555; gap: 4px; }
      .block { margin-bottom: 16px; }
      input, select, textarea {
        padding: 8px 10px; border: 1px solid #d4d4d4; border-radius: 8px; font-size: 14px;
        font-family: inherit;
      }
      input.small { max-width: 120px; }
      textarea { resize: vertical; width: 100%; box-sizing: border-box; }
      .muted { font-size: 11px; color: #6b7280; }
      .warn {
        background: #fff4e5; border: 1px solid #f0c98a; color: #a15c07;
        border-radius: 8px; padding: 10px 12px; font-size: 12px; line-height: 1.4;
        align-self: end;
      }
      .actions { margin-top: 8px; display: flex; align-items: center; gap: 12px; }
      button.primary {
        background: #044f60; color: #fff; border: none; border-radius: 8px;
        padding: 10px 18px; font-weight: 600; cursor: pointer;
      }
      button.primary:disabled { opacity: 0.6; cursor: default; }
      .ok { color: #1f6f43; font-size: 13px; }
      .err { color: #c0392b; font-size: 13px; }

      /* Preview */
      .preview-col { position: sticky; top: 24px; }
      .preview {
        border: 1px solid #e6e6e6; border-radius: 16px; padding: 20px;
        background: linear-gradient(180deg, #f9fbfa 0%, #fff 100%);
      }
      .p-title { font-size: 18px; font-weight: 700; color: #1a1a1a; }
      .p-version {
        display: inline-block; margin: 4px 0 12px; font-size: 11px; color: #6b6b6b;
        background: #eef2f0; border-radius: 999px; padding: 2px 8px;
      }
      .p-list { margin: 0; padding-left: 18px; }
      .p-list li { font-size: 13px; color: #444; line-height: 1.45; margin-bottom: 10px; }
      .p-list strong { color: #1a1a1a; }
    `,
  ],
})
export class CareTermsPageComponent implements OnInit {
  loading = true;
  saving = false;
  successMsg = '';
  errorMsg = '';

  private readonly defaults: CareTermsModel = {
    version: '1',
    title: 'Care & Service Terms',
    text: DEFAULT_CARE_TERMS_TEXT,
  };

  model: CareTermsModel = { ...this.defaults };

  constructor(private settings: SettingsService) {}

  ngOnInit(): void {
    this.settings.get().subscribe({
      next: (cfg) => {
        this.model = {
          version: this.pick(cfg, 'care_terms_version', this.defaults.version),
          title: this.pick(cfg, 'care_terms_title', this.defaults.title),
          text: this.pick(cfg, 'care_terms_text', this.defaults.text),
        };
        this.loading = false;
      },
      error: () => {
        this.loading = false;
      },
    });
  }

  /** Return the config value for `key`, falling back to `fallback` when missing/empty. */
  private pick(cfg: ConfigMap, key: string, fallback: string): string {
    const v = cfg?.[key];
    return v === undefined || v === null || v === '' ? fallback : v;
  }

  get previewLines(): PreviewLine[] {
    return (this.model.text || '')
      .split('\n')
      .map((l) => l.trim())
      .filter((l) => l.length > 0)
      .map((line) => {
        const idx = line.indexOf(':');
        if (idx > -1) {
          return {
            heading: line.slice(0, idx).trim(),
            body: line.slice(idx + 1).trim(),
          };
        }
        return { heading: '', body: line };
      });
  }

  save(): void {
    this.successMsg = '';
    this.errorMsg = '';
    this.saving = true;
    const updates: ConfigMap = {
      care_terms_version: this.model.version,
      care_terms_title: this.model.title,
      care_terms_text: this.model.text,
    };
    this.settings.save(updates).subscribe({
      next: () => {
        this.saving = false;
        this.successMsg = 'Saved.';
      },
      error: (e) => {
        this.saving = false;
        this.errorMsg =
          e?.error?.message || e?.error?.error || 'Failed to save settings.';
      },
    });
  }
}
