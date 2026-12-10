import { Component, OnDestroy, OnInit } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { HttpClient } from '@angular/common/http';
import { Subject, Subscription, debounceTime, switchMap, map, catchError, of } from 'rxjs';
import { environment } from '../../../environments/environment';
import { SettingsService, ConfigMap } from '../settings/settings.service';

/** What the server will really send the app (same builder as the app endpoint). */
interface WelcomePopupPreview {
  title: string;
  message: string;
  rewardText: string;
  couponCode: string;
  couponProblem: string | null;
  welcomeAmount: number;
  welcomeExpiryDays: number;
}

interface WelcomePopupModel {
  enabled: string; // 'true' | 'false'
  audience: string; // 'new' | 'all'
  frequency: string; // 'once' | 'daily' | 'every'
  title: string;
  message: string;
  emoji: string;
  imageUrl: string;
  celebration: string; // 'confetti' | 'balloons' | 'none'
  couponCode: string;
  buttonLabel: string;
  buttonAction: string; // 'dismiss' | 'offers' | 'book'
  startDate: string;
  endDate: string;
}

@Component({
  selector: 'app-welcome-popup-page',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="page">
      <h1>Welcome Popup</h1>
      <p class="sub">
        Configure the post-login celebration popup customers see in the app.
        The gift line is never typed here: it is built from the coupon below
        (Coupons page) or, if there is none, from the welcome money in
        Settings, so the popup always matches what the customer really gets.
      </p>

      <p *ngIf="loading">Loading…</p>

      <div class="layout" *ngIf="!loading">
        <!-- Config -->
        <div class="card config">
          <!-- Enable -->
          <label class="block">
            Enable popup
            <div class="seg">
              <button
                type="button"
                [class.on]="model.enabled === 'true'"
                (click)="model.enabled = 'true'"
              >
                Yes
              </button>
              <button
                type="button"
                [class.on]="model.enabled === 'false'"
                (click)="model.enabled = 'false'"
              >
                No
              </button>
            </div>
          </label>

          <!-- Audience -->
          <label class="block">
            Show to
            <div class="seg">
              <button
                type="button"
                [class.on]="model.audience === 'new'"
                (click)="model.audience = 'new'"
              >
                New users (after signup)
              </button>
              <button
                type="button"
                [class.on]="model.audience === 'all'"
                (click)="model.audience = 'all'"
              >
                Every login
              </button>
            </div>
          </label>

          <!-- Frequency -->
          <label class="block">
            Frequency
            <div class="seg">
              <button
                type="button"
                [class.on]="model.frequency === 'once'"
                (click)="model.frequency = 'once'"
              >
                Once ever
              </button>
              <button
                type="button"
                [class.on]="model.frequency === 'daily'"
                (click)="model.frequency = 'daily'"
              >
                Once a day
              </button>
              <button
                type="button"
                [class.on]="model.frequency === 'every'"
                (click)="model.frequency = 'every'"
              >
                Every login
              </button>
            </div>
          </label>

          <!-- Title -->
          <label class="block">
            Title
            <input [(ngModel)]="model.title" (ngModelChange)="refreshPreview()" placeholder="Welcome to Pezvo, {name}!" />
            <span class="hint">{{ placeholderHint }}</span>
          </label>

          <!-- Message -->
          <label class="block">
            Message
            <textarea rows="3" [(ngModel)]="model.message" (ngModelChange)="refreshPreview()"></textarea>
            <span class="hint">Keep it short and plain. Don't type amounts — use the placeholders above.</span>
          </label>

          <div class="grid">
            <label>
              Icon (emoji)
              <input [(ngModel)]="model.emoji" placeholder="🎉" />
            </label>
            <label>
              Image URL
              <input [(ngModel)]="model.imageUrl" placeholder="https://…" />
              <span class="hint">Optional — overrides the emoji.</span>
            </label>
          </div>

          <!-- Celebration -->
          <label class="block">
            Celebration style
            <div class="seg">
              <button
                type="button"
                [class.on]="model.celebration === 'confetti'"
                (click)="model.celebration = 'confetti'"
              >
                Confetti
              </button>
              <button
                type="button"
                [class.on]="model.celebration === 'balloons'"
                (click)="model.celebration = 'balloons'"
              >
                Balloons
              </button>
              <button
                type="button"
                [class.on]="model.celebration === 'none'"
                (click)="model.celebration = 'none'"
              >
                None
              </button>
            </div>
          </label>

          <div class="grid">
            <label>
              Coupon code (optional)
              <input [(ngModel)]="model.couponCode" (ngModelChange)="refreshPreview()" placeholder="e.g. HELLO20" />
              <span class="hint">Must exist on the Coupons page. Leave empty to show the welcome money.</span>
              <span class="err" *ngIf="preview?.couponProblem">
                {{ preview?.couponProblem }} The popup will show the welcome money instead.
              </span>
            </label>
            <label>
              Gift line (automatic)
              <input [value]="preview?.rewardText || '— nothing to show —'" readonly class="ro" />
              <span class="hint">From the coupon, or Settings → welcome money.</span>
            </label>
          </div>

          <div class="grid">
            <label>
              Button label
              <input [(ngModel)]="model.buttonLabel" placeholder="Book my first pickup" />
            </label>
            <label>
              Button action
              <select [(ngModel)]="model.buttonAction">
                <option value="dismiss">Dismiss</option>
                <option value="offers">Go to offers</option>
                <option value="book">Book pickup</option>
              </select>
            </label>
          </div>

          <div class="grid">
            <label>
              Show only from (optional)
              <input type="date" [(ngModel)]="model.startDate" />
            </label>
            <label>
              …until (optional)
              <input type="date" [(ngModel)]="model.endDate" />
            </label>
          </div>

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
            <div class="preview" [class.dim]="model.enabled !== 'true'">
              <div class="p-banner" *ngIf="model.imageUrl">
                <img [src]="model.imageUrl" alt="banner" />
              </div>
              <div class="p-emoji" *ngIf="!model.imageUrl">{{ model.emoji || '🎉' }}</div>
              <div class="p-title">{{ preview?.title }}</div>
              <div class="p-message">{{ preview?.message }}</div>
              <div class="p-reward" *ngIf="preview?.rewardText">
                🎁 {{ preview?.rewardText }}
                <span class="p-coupon" *ngIf="preview?.couponCode">Use code {{ preview?.couponCode }}</span>
              </div>
              <button type="button" class="p-btn">{{ model.buttonLabel || 'Continue' }}</button>
            </div>
            <p class="hint">Shown as a new customer named Riya would see it.</p>
            <p class="hint" *ngIf="previewError">{{ previewError }}</p>
            <p class="hint" *ngIf="model.enabled !== 'true'">
              Popup is disabled — customers won't see this.
            </p>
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
      .sub code { background: #f1f5f9; padding: 1px 5px; border-radius: 4px; font-size: 12px; }
      .card {
        background: #fff; color: #1f2937; border: 1px solid #e6e6e6; border-radius: 12px;
        padding: 20px; margin-bottom: 20px;
      }
      h2 { font-size: 15px; margin: 0 0 16px; }
      .layout { display: grid; grid-template-columns: 1fr 340px; gap: 20px; align-items: start; }
      @media (max-width: 900px) { .layout { grid-template-columns: 1fr; } }
      .grid { display: grid; grid-template-columns: 1fr 1fr; gap: 14px; margin-bottom: 16px; }
      label { display: flex; flex-direction: column; font-size: 12px; color: #555; gap: 4px; }
      .block { margin-bottom: 16px; }
      input, select, textarea {
        padding: 8px 10px; border: 1px solid #d4d4d4; border-radius: 8px; font-size: 14px;
        font-family: inherit;
      }
      textarea { resize: vertical; }
      input.ro { background: #f8fafc; color: #374151; }
      .hint { font-size: 11px; color: #6b7280; }
      .actions { margin-top: 8px; display: flex; align-items: center; gap: 12px; }
      button.primary {
        background: #044f60; color: #fff; border: none; border-radius: 8px;
        padding: 10px 18px; font-weight: 600; cursor: pointer;
      }
      button.primary:disabled { opacity: 0.6; cursor: default; }
      .ok { color: #1f6f43; font-size: 13px; }
      .err { color: #c0392b; font-size: 13px; }

      /* Segmented control */
      .seg { display: inline-flex; flex-wrap: wrap; gap: 6px; margin-top: 2px; }
      .seg button {
        background: #f4f4f5; border: 1px solid #e0e0e0; color: #555;
        border-radius: 8px; padding: 8px 14px; font-size: 13px; font-weight: 600;
        cursor: pointer;
      }
      .seg button.on {
        background: #e6f4ec; border-color: #1f6f43; color: #1f6f43;
      }

      /* Preview */
      .preview-col { position: sticky; top: 24px; }
      .preview {
        border: 1px solid #e6e6e6; border-radius: 16px; padding: 24px 20px;
        text-align: center; background: linear-gradient(180deg, #f9fbfa 0%, #fff 100%);
      }
      .preview.dim { opacity: 0.5; }
      .p-banner img { width: 100%; border-radius: 12px; margin-bottom: 12px; display: block; }
      .p-emoji { font-size: 44px; line-height: 1; margin-bottom: 12px; }
      .p-title { font-size: 18px; font-weight: 700; margin-bottom: 8px; color: #1a1a1a; }
      .p-message { font-size: 13px; color: #666; margin-bottom: 14px; line-height: 1.4; }
      .p-reward {
        display: inline-flex; align-items: center; gap: 8px;
        background: #fff4e5; color: #b45309; font-size: 12px; font-weight: 600;
        padding: 6px 12px; border-radius: 999px; margin-bottom: 16px;
      }
      .p-coupon {
        background: #fff; color: #1f2937; border: 1px dashed #b45309; color: #b45309;
        font-family: monospace; font-size: 11px; padding: 1px 6px; border-radius: 6px;
      }
      .p-btn {
        display: block; width: 100%; background: #044f60; color: #fff; border: none;
        border-radius: 10px; padding: 12px; font-size: 14px; font-weight: 600; cursor: default;
      }
    `,
  ],
})
export class WelcomePopupPageComponent implements OnInit, OnDestroy {
  loading = true;
  preview: WelcomePopupPreview | null = null;
  previewError = '';
  private readonly preview$ = new Subject<void>();
  private previewSub?: Subscription;
  readonly placeholderHint =
    'You can use {name} (first name), {welcome_amount} (welcome money, e.g. ₹300) and {expiry_days}.';
  saving = false;
  successMsg = '';
  errorMsg = '';

  private readonly defaults: WelcomePopupModel = {
    enabled: 'true',
    audience: 'new',
    frequency: 'once',
    title: 'Welcome to Pezvo, {name}!',
    message: "We pick up, clean and bring back your clothes. Here's a welcome gift for your first order.",
    emoji: '🎉',
    imageUrl: '',
    celebration: 'confetti',
    couponCode: '',
    buttonLabel: 'Book my first pickup',
    buttonAction: 'book',
    startDate: '',
    endDate: '',
  };

  model: WelcomePopupModel = { ...this.defaults };

  constructor(private settings: SettingsService, private http: HttpClient) {}

  ngOnInit(): void {
    this.previewSub = this.preview$
      .pipe(
        debounceTime(300),
        switchMap(() =>
          this.http
            .post<{ data: WelcomePopupPreview }>(
              `${environment.apiBaseUrl}/api/admin/welcome-popup/preview`,
              { title: this.model.title, message: this.model.message, couponCode: this.model.couponCode },
            )
            .pipe(
              map((r) => ({ ok: true as const, data: r.data })),
              catchError(() => of({ ok: false as const, data: null })),
            ),
        ),
      )
      .subscribe((r) => {
        this.previewError = r.ok ? '' : 'Could not load the preview from the server.';
        if (r.ok) this.preview = r.data;
      });

    this.settings.get().subscribe({
      next: (cfg) => {
        this.model = {
          enabled: this.pick(cfg, 'welcome_popup_enabled', this.defaults.enabled),
          audience: this.pick(cfg, 'welcome_popup_audience', this.defaults.audience),
          frequency: this.pick(cfg, 'welcome_popup_frequency', this.defaults.frequency),
          title: this.pick(cfg, 'welcome_popup_title', this.defaults.title),
          message: this.pick(cfg, 'welcome_popup_message', this.defaults.message),
          emoji: this.pick(cfg, 'welcome_popup_emoji', this.defaults.emoji),
          imageUrl: this.pick(cfg, 'welcome_popup_image_url', this.defaults.imageUrl),
          celebration: this.pick(cfg, 'welcome_popup_celebration', this.defaults.celebration),
          couponCode: this.pick(cfg, 'welcome_popup_coupon_code', this.defaults.couponCode),
          buttonLabel: this.pick(cfg, 'welcome_popup_button_label', this.defaults.buttonLabel),
          buttonAction: this.pick(cfg, 'welcome_popup_button_action', this.defaults.buttonAction),
          startDate: this.pick(cfg, 'welcome_popup_start_date', this.defaults.startDate),
          endDate: this.pick(cfg, 'welcome_popup_end_date', this.defaults.endDate),
        };
        this.loading = false;
        this.refreshPreview();
      },
      error: () => {
        // Fall back to defaults if config can't be loaded.
        this.loading = false;
        this.refreshPreview();
      },
    });
  }

  ngOnDestroy(): void {
    this.previewSub?.unsubscribe();
  }

  /** Ask the server to build the popup from the current (unsaved) form. */
  refreshPreview(): void {
    this.preview$.next();
  }

  /** Return the config value for `key`, falling back to `fallback` when missing/empty. */
  private pick(cfg: ConfigMap, key: string, fallback: string): string {
    const v = cfg?.[key];
    // Empty-string overrides are meaningful only for optional fields; for those
    // the fallback is already '' so this simply keeps the stored value.
    return v === undefined || v === null || v === '' ? fallback : v;
  }

  save(): void {
    this.successMsg = '';
    this.errorMsg = '';
    this.saving = true;
    const updates: ConfigMap = {
      welcome_popup_enabled: this.model.enabled,
      welcome_popup_audience: this.model.audience,
      welcome_popup_frequency: this.model.frequency,
      welcome_popup_title: this.model.title,
      welcome_popup_message: this.model.message,
      welcome_popup_emoji: this.model.emoji,
      welcome_popup_image_url: this.model.imageUrl,
      welcome_popup_celebration: this.model.celebration,
      // Retired free-text field: the gift line is built by the server.
      welcome_popup_reward_text: '',
      welcome_popup_coupon_code: this.model.couponCode,
      welcome_popup_button_label: this.model.buttonLabel,
      welcome_popup_button_action: this.model.buttonAction,
      welcome_popup_start_date: this.model.startDate,
      welcome_popup_end_date: this.model.endDate,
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
