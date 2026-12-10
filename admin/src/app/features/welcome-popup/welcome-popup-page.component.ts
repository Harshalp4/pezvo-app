import { Component, OnDestroy, OnInit } from '@angular/core';
import { DomSanitizer, SafeResourceUrl } from '@angular/platform-browser';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { HttpClient, HttpEventType, HttpResponse } from '@angular/common/http';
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
  mediaType: MediaType;
  imageUrl: string | null;
  videoUrl: string | null;
  youtubeId: string;
  youtubeThumbnailUrl: string;
  youtubeUrlProblem: string | null;
  mediaLink: string;
  mediaLinkLabel: string;
  mediaLinkProblem: string | null;
}

type MediaType = 'image' | 'video' | 'youtube' | 'none';

interface UploadResult {
  url: string;
  previewUrl?: string | null;
}

interface UploadState {
  busy: boolean;
  pct: number;
  error: string;
}

/** Same limits as banner uploads (BannerPolicy on the server). */
const MAX_IMAGE_MB = 2;
const MAX_VIDEO_MB = 8;

interface WelcomePopupModel {
  enabled: string; // 'true' | 'false'
  audience: string; // 'new' | 'all'
  frequency: string; // 'once' | 'daily' | 'every'
  title: string;
  message: string;
  emoji: string;
  mediaType: MediaType;
  imageUrl: string;
  videoUrl: string;
  youtubeUrl: string;
  mediaLink: string;
  mediaLinkLabel: string;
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

          <!-- Picture or video -->
          <div class="block media">
            <div class="media-head">Picture or video</div>
            <span class="hint">Shown at the top of the popup. Choose one.</span>
            <div class="seg">
              <button type="button" [class.on]="model.mediaType === 'image'" (click)="setMediaType('image')">Picture</button>
              <button type="button" [class.on]="model.mediaType === 'video'" (click)="setMediaType('video')">Video</button>
              <button type="button" [class.on]="model.mediaType === 'youtube'" (click)="setMediaType('youtube')">YouTube</button>
              <button type="button" [class.on]="model.mediaType === 'none'" (click)="setMediaType('none')">None (emoji)</button>
            </div>

            <!-- Picture -->
            <ng-container *ngIf="model.mediaType === 'image'">
              <label class="block">
                Upload a picture
                <div class="upload-row">
                  <input type="file" accept="image/jpeg,image/png,image/webp" [disabled]="up.image.busy" (change)="onFile($event, 'image')" />
                  <span class="spin" *ngIf="up.image.busy">Uploading… {{ up.image.pct }}%</span>
                </div>
                <span class="err" *ngIf="up.image.error">{{ up.image.error }}</span>
                <span class="hint">JPG, PNG or WebP, up to {{ maxImageMb }} MB. A wide picture (about 2:1) looks best.</span>
              </label>
              <label class="block">
                …or paste a picture link
                <input [(ngModel)]="model.imageUrl" (ngModelChange)="refreshPreview()" placeholder="https://…" />
                <span class="hint">Uploading fills this in for you.</span>
              </label>
            </ng-container>

            <!-- Video -->
            <ng-container *ngIf="model.mediaType === 'video'">
              <label class="block">
                Upload a video
                <div class="upload-row">
                  <input type="file" accept="video/mp4,video/webm" [disabled]="up.video.busy" (change)="onFile($event, 'video')" />
                  <span class="spin" *ngIf="up.video.busy">Uploading… {{ up.video.pct }}%</span>
                </div>
                <span class="err" *ngIf="up.video.error">{{ up.video.error }}</span>
                <span class="hint">MP4 or WebM, up to {{ maxVideoMb }} MB. Keep it short (about 6 seconds). It plays on a loop with the sound off; customers can tap to turn sound on.</span>
              </label>
              <label class="block">
                …or paste a video link
                <input [(ngModel)]="model.videoUrl" (ngModelChange)="refreshPreview()" placeholder="https://…/clip.mp4" />
                <span class="hint">A direct link to an .mp4 or .webm file. For YouTube, choose YouTube above.</span>
              </label>
              <label class="block">
                Cover picture (optional)
                <div class="upload-row">
                  <input type="file" accept="image/jpeg,image/png,image/webp" [disabled]="up.image.busy" (change)="onFile($event, 'image')" />
                  <span class="spin" *ngIf="up.image.busy">Uploading… {{ up.image.pct }}%</span>
                </div>
                <input [(ngModel)]="model.imageUrl" (ngModelChange)="refreshPreview()" placeholder="https://… (or upload)" />
                <span class="err" *ngIf="up.image.error">{{ up.image.error }}</span>
                <span class="hint">Shown while the video loads, if it can't play, and in older app versions.</span>
              </label>
            </ng-container>

            <!-- YouTube -->
            <ng-container *ngIf="model.mediaType === 'youtube'">
              <label class="block">
                YouTube link
                <input [(ngModel)]="model.youtubeUrl" (ngModelChange)="refreshPreview()" placeholder="https://youtu.be/… or https://www.youtube.com/watch?v=…" />
                <span class="err" *ngIf="preview?.youtubeUrlProblem">{{ preview?.youtubeUrlProblem }}</span>
                <span class="ok" *ngIf="model.youtubeUrl && preview?.youtubeId">Found video {{ preview?.youtubeId }}.</span>
                <span class="hint">Paste any YouTube link: normal, short (youtu.be), Shorts or embed. The video plays inside the popup with the sound off, on a loop; customers can tap it to turn sound on. Tapping it never leaves the app. If the video's owner doesn't allow it to be played in other apps, customers see its picture with "Can't play here".</span>
              </label>
            </ng-container>

            <span class="warn" *ngIf="mediaWarning">{{ mediaWarning }}</span>

            <div class="grid link-grid">
              <label>
                Link when tapped (optional)
                <input [(ngModel)]="model.mediaLink" (ngModelChange)="refreshPreview()" placeholder="https://… or /home/services" />
                <span class="err" *ngIf="preview?.mediaLinkProblem">{{ preview?.mediaLinkProblem }}</span>
                <span class="hint">Shown as a small link under the picture or video. A web link (https://…) or an app page such as /home/services, /home/rewards or /home/services/&lt;id&gt;. The picture or video itself never opens a link.</span>
              </label>
              <label>
                Link text (optional)
                <input [(ngModel)]="model.mediaLinkLabel" (ngModelChange)="refreshPreview()" maxlength="40" placeholder="e.g. Watch on YouTube, See offer" />
                <span class="hint">Leave empty for “Learn more”.</span>
              </label>
            </div>
          </div>

          <div class="grid">
            <label>
              Icon (emoji)
              <input [(ngModel)]="model.emoji" placeholder="🎉" />
              <span class="hint">Shown when there's no picture or video, or if it fails to load.</span>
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
              <ng-container [ngSwitch]="previewMedia">
                <div class="p-banner" *ngSwitchCase="'image'">
                  <img [src]="previewImage" alt="Popup picture" />
                </div>
                <div class="p-banner" *ngSwitchCase="'video'">
                  <video
                    [src]="previewVideo"
                    [poster]="previewImage || ''"
                    muted
                    autoplay
                    loop
                    playsinline
                  ></video>
                </div>
                <div class="p-banner p-yt" *ngSwitchCase="'youtube'">
                  <iframe
                    *ngIf="youtubeEmbed as src; else ytThumb"
                    [src]="src"
                    title="YouTube video preview"
                    allow="autoplay; encrypted-media; picture-in-picture"
                    referrerpolicy="strict-origin-when-cross-origin"
                  ></iframe>
                  <ng-template #ytThumb>
                    <img [src]="preview?.youtubeThumbnailUrl" alt="YouTube video" />
                  </ng-template>
                </div>
                <div class="p-emoji" *ngSwitchDefault>{{ model.emoji || '🎉' }}</div>
              </ng-container>
              <a
                class="p-link"
                *ngIf="preview?.mediaLink"
                [href]="preview?.mediaLink?.startsWith('/') ? null : preview?.mediaLink"
                target="_blank"
                rel="noopener"
              >{{ preview?.mediaLinkLabel }} ›</a>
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
      .p-banner img, .p-banner video {
        width: 100%; aspect-ratio: 2 / 1; object-fit: cover; border-radius: 12px;
        margin-bottom: 12px; display: block; background: #f1f1f1;
      }
      .p-yt iframe {
        width: 100%; aspect-ratio: 16 / 9; border: 0; border-radius: 12px;
        margin-bottom: 12px; display: block; background: #111827;
      }
      .p-link {
        display: inline-block; font-size: 12px; font-weight: 600; color: #044f60;
        margin: -4px 0 12px; text-decoration: none;
      }
      .link-grid { margin: 12px 0 0; }
      .media { border: 1px solid #eee; border-radius: 10px; padding: 12px; display: flex; flex-direction: column; gap: 6px; }
      .media .block { margin: 10px 0 0; }
      .media-head { font-size: 13px; font-weight: 600; color: #374151; }
      .upload-row { display: flex; align-items: center; gap: 10px; flex-wrap: wrap; }
      .spin { font-size: 12px; color: #044f60; }
      .warn { font-size: 12px; color: #b45309; }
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
    mediaType: 'none',
    imageUrl: '',
    videoUrl: '',
    youtubeUrl: '',
    mediaLink: '',
    mediaLinkLabel: '',
    celebration: 'confetti',
    couponCode: '',
    buttonLabel: 'Book my first pickup',
    buttonAction: 'book',
    startDate: '',
    endDate: '',
  };

  model: WelcomePopupModel = { ...this.defaults };

  readonly maxImageMb = MAX_IMAGE_MB;
  readonly maxVideoMb = MAX_VIDEO_MB;
  up: { image: UploadState; video: UploadState } = {
    image: this.blankUpload(),
    video: this.blankUpload(),
  };

  constructor(
    private settings: SettingsService,
    private http: HttpClient,
    private sanitizer: DomSanitizer,
  ) {}

  private embedId = '';
  private embedUrl: SafeResourceUrl | null = null;

  /**
   * Muted, looping youtube-nocookie player for the preview. Only built from
   * the server-checked 11-character id, and cached so Angular doesn't reload
   * the iframe on every change detection.
   */
  get youtubeEmbed(): SafeResourceUrl | null {
    const id = this.preview?.youtubeId || '';
    if (!/^[A-Za-z0-9_-]{11}$/.test(id)) return null;
    if (id !== this.embedId) {
      this.embedId = id;
      const q = `autoplay=1&mute=1&loop=1&playlist=${id}&playsinline=1&controls=0&rel=0&modestbranding=1&iv_load_policy=3`;
      this.embedUrl = this.sanitizer.bypassSecurityTrustResourceUrl(
        `https://www.youtube-nocookie.com/embed/${id}?${q}`,
      );
    }
    return this.embedUrl;
  }

  ngOnInit(): void {
    this.previewSub = this.preview$
      .pipe(
        debounceTime(300),
        switchMap(() =>
          this.http
            .post<{ data: WelcomePopupPreview }>(
              `${environment.apiBaseUrl}/api/admin/welcome-popup/preview`,
              {
                title: this.model.title,
                message: this.model.message,
                couponCode: this.model.couponCode,
                mediaType: this.model.mediaType,
                imageUrl: this.model.imageUrl,
                videoUrl: this.model.videoUrl,
                youtubeUrl: this.model.youtubeUrl,
                mediaLink: this.model.mediaLink,
                mediaLinkLabel: this.model.mediaLinkLabel,
              },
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
          // Before this setting existed, a picture link meant "show the picture".
          mediaType: this.pickMediaType(cfg),
          videoUrl: this.pick(cfg, 'welcome_popup_video_url', this.defaults.videoUrl),
          youtubeUrl: this.pick(cfg, 'welcome_popup_youtube_url', this.defaults.youtubeUrl),
          mediaLink: this.pick(cfg, 'welcome_popup_media_link', this.defaults.mediaLink),
          mediaLinkLabel: this.pick(cfg, 'welcome_popup_media_link_label', this.defaults.mediaLinkLabel),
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

  private pickMediaType(cfg: ConfigMap): MediaType {
    const v = (cfg?.['welcome_popup_media_type'] || '').trim().toLowerCase();
    if (v === 'image' || v === 'video' || v === 'youtube' || v === 'none') return v;
    return (cfg?.['welcome_popup_image_url'] || '').trim() ? 'image' : 'none';
  }

  setMediaType(t: MediaType): void {
    this.model.mediaType = t;
    this.refreshPreview();
  }

  /** What the app will actually show (server decides; falls back when media is missing). */
  get previewMedia(): MediaType {
    if (!this.preview) return 'none';
    return this.preview.mediaType;
  }

  get previewImage(): string {
    return this.preview?.imageUrl || '';
  }

  get previewVideo(): string {
    return this.preview?.videoUrl || '';
  }

  /** Plain-English note when the chosen type has nothing to show yet. */
  get mediaWarning(): string {
    if (!this.preview || this.model.mediaType === 'none') return '';
    if (this.preview.mediaType === this.model.mediaType) return '';
    const missing =
      this.model.mediaType === 'image'
        ? 'Add a picture'
        : this.model.mediaType === 'video'
          ? 'Add a video'
          : 'Add a valid YouTube link';
    const fallback = this.preview.mediaType === 'image' ? 'the picture' : 'the emoji';
    return `${missing} — until then customers see ${fallback}.`;
  }

  private blankUpload(): UploadState {
    return { busy: false, pct: 0, error: '' };
  }

  onFile(ev: Event, kind: 'image' | 'video'): void {
    const input = ev.target as HTMLInputElement;
    const file = input.files?.[0];
    if (!file) return;
    const state = this.blankUpload();
    this.up[kind] = state;

    const maxMb = kind === 'image' ? MAX_IMAGE_MB : MAX_VIDEO_MB;
    const okTypes = kind === 'image' ? ['image/jpeg', 'image/png', 'image/webp'] : ['video/mp4', 'video/webm'];
    if (!okTypes.includes(file.type)) {
      state.error = kind === 'image' ? 'Picture must be JPG, PNG or WebP.' : 'Video must be MP4 or WebM.';
      input.value = '';
      return;
    }
    if (file.size > maxMb * 1024 * 1024) {
      state.error = `File is too big — keep it under ${maxMb} MB.`;
      input.value = '';
      return;
    }

    state.busy = true;
    const form = new FormData();
    form.append('file', file, file.name);
    form.append('kind', kind);
    this.http
      .post<{ data: UploadResult; message?: string }>(
        `${environment.apiBaseUrl}/api/admin/welcome-popup/upload`,
        form,
        { reportProgress: true, observe: 'events' },
      )
      .subscribe({
        next: (event) => {
          if (event.type === HttpEventType.UploadProgress && event.total) {
            state.pct = Math.min(99, Math.round((event.loaded / event.total) * 100));
          } else if (event instanceof HttpResponse) {
            state.busy = false;
            const res = event.body?.data;
            if (!res?.url) {
              state.error = event.body?.message || 'Upload failed.';
              return;
            }
            state.pct = 100;
            if (kind === 'image') this.model.imageUrl = res.url;
            else this.model.videoUrl = res.url;
            this.refreshPreview();
          }
        },
        error: (e) => {
          state.busy = false;
          state.pct = 0;
          state.error = e?.error?.message || 'Upload failed.';
          input.value = '';
        },
        complete: () => {
          input.value = '';
        },
      });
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
      welcome_popup_media_type: this.model.mediaType,
      welcome_popup_image_url: this.model.imageUrl,
      welcome_popup_video_url: this.model.videoUrl,
      welcome_popup_youtube_url: this.model.youtubeUrl,
      welcome_popup_media_link: this.model.mediaLink.trim(),
      welcome_popup_media_link_label: this.model.mediaLinkLabel.trim(),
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
