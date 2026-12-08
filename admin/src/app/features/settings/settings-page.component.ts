import { Component, OnInit } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { SettingsService, ConfigMap } from './settings.service';

interface Field {
  key: string;
  label: string;
  hint: string;
  def: string;
  type?: 'number' | 'text';
}

@Component({
  selector: 'app-settings-page',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <div class="page">
      <h1>Pricing & Rewards Settings</h1>
      <p class="sub">
        These values are the single source of truth — both the customer app and
        the order engine read them, so changes apply to new orders immediately.
      </p>

      <div class="card" *ngIf="!loading">
        <label *ngFor="let f of fields">
          <span class="lbl">{{ f.label }}</span>
          <input
            [type]="f.type || 'number'"
            [class.text]="(f.type || 'number') === 'text'"
            [(ngModel)]="model[f.key]"
          />
          <span class="hint">{{ f.hint }}</span>
        </label>

        <div class="section-head">☀️ Golden hour</div>
        <label class="toggle">
          <input type="checkbox" [(ngModel)]="goldenHourEnabled" />
          <span class="lbl">Golden hour enabled</span>
        </label>
        <span class="hint toggle-hint">
          Marks one pickup slot per day as Golden Hour. Customers who book it earn bonus coins when the order is delivered.
        </span>
        <label>
          <span class="lbl">Golden hour bonus coins</span>
          <input
            type="number"
            min="0"
            max="10000"
            step="1"
            [(ngModel)]="goldenHourCoins"
            [disabled]="!goldenHourEnabled"
          />
          <span class="hint">Coins credited on delivery for a Golden Hour pickup (whole number, 0–10000).</span>
        </label>

        <div class="section-head">✨ Customer app extras</div>
        <label class="toggle">
          <input type="checkbox" [(ngModel)]="extras.savingsJarEnabled" />
          <span class="lbl">Savings jar</span>
        </label>
        <span class="hint toggle-hint">Shows customers how much they've saved with Pezvo (coins, offers and wallet) on the app.</span>

        <label class="toggle">
          <input type="checkbox" [(ngModel)]="extras.festiveEnabled" />
          <span class="lbl">Festive banner</span>
        </label>
        <span class="hint toggle-hint">A festive wardrobe-care banner on the app home screen. Hidden outside the optional date window.</span>
        <label>
          <span class="lbl">Festive banner — title</span>
          <input type="text" class="text" maxlength="80" [(ngModel)]="extras.festiveTitle" [disabled]="!extras.festiveEnabled" />
        </label>
        <label>
          <span class="lbl">Festive banner — subtitle</span>
          <input type="text" class="text" maxlength="160" [(ngModel)]="extras.festiveSubtitle" [disabled]="!extras.festiveEnabled" />
        </label>
        <label>
          <span class="lbl">Festive banner — promo code (optional)</span>
          <input type="text" maxlength="40" [(ngModel)]="extras.festiveCode" [disabled]="!extras.festiveEnabled" />
          <span class="hint">An existing coupon code the banner applies at checkout. Leave blank for no code.</span>
        </label>
        <div class="row">
          <label>
            <span class="lbl">Starts (optional)</span>
            <input type="date" [(ngModel)]="extras.festiveStarts" [disabled]="!extras.festiveEnabled" />
          </label>
          <label>
            <span class="lbl">Ends (optional)</span>
            <input type="date" [(ngModel)]="extras.festiveEnds" [disabled]="!extras.festiveEnabled" />
          </label>
        </div>

        <label class="toggle">
          <input type="checkbox" [(ngModel)]="extras.carePromiseEnabled" />
          <span class="lbl">Care promise</span>
        </label>
        <span class="hint toggle-hint">A short care promise card customers see on the app.</span>
        <label>
          <span class="lbl">Care promise — title</span>
          <input type="text" class="text" maxlength="80" [(ngModel)]="extras.carePromiseTitle" [disabled]="!extras.carePromiseEnabled" />
        </label>
        <label>
          <span class="lbl">Care promise — text</span>
          <textarea rows="3" maxlength="400" [(ngModel)]="extras.carePromiseText" [disabled]="!extras.carePromiseEnabled"></textarea>
        </label>

        <label class="toggle">
          <input type="checkbox" [(ngModel)]="extras.giftCardsEnabled" />
          <span class="lbl">Gift cards</span>
        </label>
        <span class="hint toggle-hint">Lets customers redeem gift card codes (generated in Marketing → Gift cards) into their wallet.</span>

        <label class="toggle">
          <input type="checkbox" [(ngModel)]="extras.walletCouponExclusive" />
          <span class="lbl">Coupon or wallet, not both</span>
        </label>
        <span class="hint toggle-hint">On: an order uses either a coupon or the wallet. The app explains the choice to the customer. Off: the coupon comes off first and the wallet pays the rest.</span>

        <div class="section-head">🤖 AI Assistant</div>
        <label *ngFor="let f of secretFields">
          <span class="lbl">{{ f.label }}</span>
          <input
            type="password"
            class="text"
            autocomplete="off"
            [placeholder]="secretStatus[f.key] ? 'Saved (' + secretStatus[f.key] + ') — paste a new key to replace' : 'Not set — paste key to enable'"
            [(ngModel)]="secretModel[f.key]"
          />
          <span class="hint">{{ f.hint }}</span>
        </label>

        <div class="actions">
          <button class="primary" (click)="save()" [disabled]="saving">
            {{ saving ? 'Saving…' : 'Save settings' }}
          </button>
          <span class="ok" *ngIf="savedMsg">{{ savedMsg }}</span>
          <span class="err" *ngIf="errorMsg">{{ errorMsg }}</span>
        </div>
      </div>
      <p *ngIf="loading">Loading…</p>
    </div>
  `,
  styles: [
    `
      .page { padding: 24px; max-width: 720px; }
      h1 { margin: 0 0 4px; font-size: 22px; }
      .sub { color: #6b6b6b; margin: 0 0 20px; }
      .card {
        background: #fff; color: #1f2937; border: 1px solid #e6e6e6; border-radius: 12px;
        padding: 20px; display: flex; flex-direction: column; gap: 18px;
      }
      label { display: flex; flex-direction: column; gap: 4px; }
      .lbl { font-size: 13px; font-weight: 600; color: #333; }
      input {
        padding: 9px 11px; border: 1px solid #d4d4d4; border-radius: 8px;
        font-size: 14px; max-width: 220px;
      }
      input.text { max-width: 360px; }
      textarea {
        padding: 9px 11px; border: 1px solid #d4d4d4; border-radius: 8px;
        font-size: 14px; max-width: 480px; font-family: inherit; resize: vertical;
      }
      .row { display: flex; gap: 16px; flex-wrap: wrap; }
      .hint { font-size: 11px; color: #999; }
      label.toggle { flex-direction: row; align-items: center; gap: 10px; }
      label.toggle input { width: 18px; height: 18px; max-width: none; padding: 0; }
      .toggle-hint { margin-top: -12px; }
      .section-head {
        font-size: 13px; font-weight: 700; color: #1f2937; letter-spacing: .02em;
        border-top: 1px solid #ececec; padding-top: 16px; margin-top: 2px;
      }
      .actions { display: flex; align-items: center; gap: 12px; margin-top: 4px; }
      button.primary {
        background: #044f60; color: #fff; border: none; border-radius: 8px;
        padding: 10px 18px; font-weight: 600; cursor: pointer;
      }
      button.primary:disabled { opacity: 0.6; cursor: default; }
      .ok { color: #1f6f43; font-size: 13px; }
      .err { color: #c0392b; font-size: 13px; }
    `,
  ],
})
export class SettingsPageComponent implements OnInit {
  loading = true;
  saving = false;
  savedMsg = '';
  errorMsg = '';

  readonly fields: Field[] = [
    { key: 'student_discount_percent', label: 'Student discount', hint: '% off the bill for verified students', def: '20' },
    { key: 'coin_earn_percent', label: 'Coins earned', hint: '% of the bill earned back as coins (1% = 1 coin per ₹1 spent at 10 coins/₹)', def: '1' },
    { key: 'max_coin_redemption_percent', label: 'Max coin redemption', hint: 'Most a customer can pay with coins, as % of the bill', def: '10' },
    { key: 'coins_per_rupee', label: 'Coins per ₹1', hint: 'How many coins equal ₹1 (10 = 1 coin worth ₹0.10)', def: '10' },
    { key: 'express_charge_percent', label: 'Express delivery charge', hint: '% of the bill for express (set 0 to make it free)', def: '0' },
    { key: 'min_order_value', label: 'Minimum order value (₹)', hint: 'Orders below this amount are charged this minimum. Set 0 to disable.', def: '0' },

    // ── Wallet rules ──
    { key: 'welcome_wallet_amount', label: 'Welcome wallet money (₹)', hint: 'Added to the wallet of every new customer at sign-up. Set 0 to stop.', def: '300' },
    { key: 'welcome_wallet_expiry_days', label: 'Welcome money valid for (days)', hint: 'Unspent welcome money is taken back after this many days. Set 0 for no expiry.', def: '90' },
    { key: 'wallet_max_percent_per_order', label: 'Wallet use per order (% of items)', hint: 'Most of one order the wallet can pay, as % of the items total. Set 0 for no % limit.', def: '20' },
    { key: 'wallet_max_rupees_per_order', label: 'Wallet use per order (max ₹)', hint: 'Most wallet money one order can use. With 20% and ₹75, ₹300 lasts 4+ orders. Set 0 for no ₹ limit.', def: '75' },

    // ── Loyalty stamp card: every Nth order free ──
    { key: 'loyalty_free_order_enabled', label: 'Free order stamp card', hint: 'Type true to run the stamp card (every Nth order free), or false to stop issuing new free orders.', def: 'true', type: 'text' },
    { key: 'loyalty_orders_needed', label: 'Orders for a free order', hint: 'Delivered orders needed on the card. 5 = the 6th order is free.', def: '5' },
    { key: 'loyalty_min_order_amount', label: 'Stamp minimum (₹ items total)', hint: 'Only orders with at least this items total earn a stamp.', def: '300' },
    { key: 'loyalty_window_days', label: 'Stamp card window (days)', hint: 'Stamps older than this drop off the card.', def: '60' },
    { key: 'loyalty_reward_cap', label: 'Free order worth up to (₹)', hint: 'The free order is a personal coupon worth up to this much.', def: '300' },
    // ── App Home: gold rewards ribbon fixed above the tab bar ──
    { key: 'home_rewards_ribbon_enabled', label: 'Home rewards ribbon', hint: 'Type true to show the gold ribbon at the bottom of app Home (scratch card / free spin / rewards), or false to hide it.', def: 'true', type: 'text' },
    { key: 'home_ribbon_scratch_text', label: 'Home ribbon — scratch card waiting', hint: 'Shown when the customer has an unscratched card. {n} is replaced by how many.', def: 'You have {n} scratch card(s) waiting', type: 'text' },
    { key: 'home_ribbon_spin_text', label: 'Home ribbon — free spin ready', hint: "Shown when today's free spin hasn't been used.", def: 'Your free spin is ready · win coins', type: 'text' },
    { key: 'home_ribbon_text', label: 'Home ribbon — otherwise', hint: 'Shown the rest of the time. Leave blank to hide the ribbon when there is no spin or scratch card.', def: 'Games, coins and your free 6th order', type: 'text' },
    { key: 'loyalty_reward_valid_days', label: 'Free order valid for (days)', hint: 'Days the customer has to use the free order.', def: '30' },

    // ── Facility: garment tags pilot ──
    { key: 'garment_tracking_mode', label: 'Garment tags (pilot)', hint: 'off = not used. optional = staff can tag an order at intake. required = every order must be tagged before processing. Orders already tagged keep their checks even if you switch this off.', def: 'off', type: 'text' },

    // ── Taxes / GST ──
    { key: 'tax_enabled', label: 'GST / tax applicable', hint: 'Type true to charge GST on invoices, or false for a plain bill with no tax. Currently false — no tax is applied.', def: 'false', type: 'text' },
    { key: 'tax_percent', label: 'GST rate (%)', hint: 'Total GST %, split as CGST + SGST on the tax invoice. Only used when tax is applicable. Confirm the correct rate with your CA.', def: '0' },
    { key: 'gstin', label: 'GSTIN', hint: "Your GST registration number, printed on tax invoices. Leave blank if you aren't GST registered.", def: '', type: 'text' },
    { key: 'invoice_business_name', label: 'Invoice — legal business name', hint: 'Legal entity name shown on invoices, e.g. Bit2sky India Pvt Ltd.', def: 'Bit2sky India Pvt Ltd', type: 'text' },
    { key: 'invoice_prefix', label: 'Invoice — number prefix', hint: 'Prefix for tax-invoice numbers, e.g. PEZVO in PEZVO/25-26/0042.', def: 'PEZVO', type: 'text' },
    { key: 'urgent_pickup_enabled', label: 'Urgent pickup enabled', hint: 'Show the customer "As soon as possible" option. Type true or false.', def: 'true', type: 'text' },
    { key: 'urgent_pickup_fee', label: 'Urgent pickup fee (₹)', hint: 'Flat fee added for an urgent pickup. Set 0 to make it free.', def: '0' },
    { key: 'urgent_hours_open', label: 'Urgent pickup — open hour', hint: 'Hour (0–23) from which the ASAP option is shown, e.g. 8 for 8 AM.', def: '8' },
    { key: 'urgent_hours_close', label: 'Urgent pickup — close hour', hint: 'Hour (0–23) after which the ASAP option is hidden, e.g. 21 for 9 PM.', def: '21' },
    { key: 'home_active_order_with_banner', label: 'Home — active order card when a banner is live', hint: 'What the app does with the customer\'s active-order card while a top banner is live. Type hide (banner replaces the card), below (banner first, card under it) or above (card stays on top).', def: 'hide', type: 'text' },

    // ── Website festive mode ──
    { key: 'festival_skin', label: 'Festival — website skin', hint: 'Turns festive mode on the website. Type none, ganeshotsav, navratri, diwali, christmas, holi or generic. Switches itself off the day after the festival date.', def: 'none', type: 'text' },
    { key: 'festival_name', label: 'Festival — name', hint: 'Shown in the ribbon and landing page, e.g. Ganeshotsav 2026.', def: '', type: 'text' },
    { key: 'festival_date', label: 'Festival — date (IST)', hint: 'yyyy-mm-dd. Book-by dates and the countdown are computed from this and the turnaround hours.', def: '', type: 'text' },
    { key: 'festival_start_date', label: 'Festival — start showing from (IST)', hint: 'Optional yyyy-mm-dd. Leave blank to start 14 days before the festival date.', def: '', type: 'text' },
    { key: 'festival_slug', label: 'Festival — landing page slug', hint: 'Lowercase letters, digits and hyphens, e.g. ganpati → pezvo.com/festival/ganpati', def: '', type: 'text' },
    { key: 'festival_ribbon_text', label: 'Festival — ribbon text', hint: 'One line for the top ribbon. The last-pickup date is added automatically.', def: '', type: 'text' },
    { key: 'festival_headline', label: 'Festival — hero headline', hint: 'Five words or fewer, e.g. Bappa is coming. Wardrobe ready?', def: '', type: 'text' },
    { key: 'festival_subline', label: 'Festival — hero support line', hint: 'One short line. Only promise what checkout enforces.', def: '', type: 'text' },
    { key: 'festival_hero_image_url', label: 'Festival — hero background (desktop)', hint: 'URL of a text-free photo with dark left side, 1920×900. Upload it in Banners as a wide image and paste the link. Leave blank to reuse the website banner image.', def: '', type: 'text' },
    { key: 'festival_hero_image_mobile_url', label: 'Festival — hero background (mobile)', hint: 'URL of a text-free square-ish photo, 1080×1080. Leave blank to reuse the desktop one.', def: '', type: 'text' },
    { key: 'festival_hero_video_url', label: 'Festival — hero background video', hint: 'Optional URL of a short silent MP4 (6–10 s, under 8 MB). Upload it in Banners as a video and paste the link. Blank = the website plays its usual care film under the festive copy.', def: '', type: 'text' },
    { key: 'festival_tips', label: 'Festival — care tips (JSON)', hint: 'JSON array of up to 6 short tips for the landing page, e.g. ["Air zari sarees before storing", "…"]. Real garment-care advice only.', def: '', type: 'text' },
    { key: 'referral_bonus_coins', label: 'Referral bonus', hint: 'Coins given to referrer and friend after the friend\'s first delivered order (10 coins = ₹1)', def: '500' },
    { key: 'upi_vpa', label: 'UPI ID (VPA)', hint: 'Merchant UPI ID for the pay-by-QR feature, e.g. pezvo@okhdfcbank. Leave blank to hide the UPI button.', def: '', type: 'text' },
    { key: 'upi_payee_name', label: 'UPI payee name', hint: "Name shown in the customer's UPI app at payment", def: 'Pezvo', type: 'text' },
    { key: 'lead_alert_emails', label: 'New-enquiry alert emails', hint: 'Comma-separated emails alerted by email whenever a callback/enquiry arrives — the fallback for when nobody has the admin portal open. Leave blank to disable.', def: '', type: 'text' },
    { key: 'min_supported_build', label: 'Customer app — min build (FORCE update)', hint: 'Lowest customer-app build allowed. Below this = hard-blocked "Update required" screen. 0 = disabled.', def: '0' },
    { key: 'recommended_build', label: 'Customer app — recommended build (SOFT update)', hint: 'Customer-app build to nudge toward. At/above min but below this shows a dismissible "Update available" prompt. 0 = disabled.', def: '0' },
    { key: 'ops_min_supported_build', label: 'Ops app — min build (FORCE update)', hint: 'Lowest ops-app build allowed for riders/operators. Below this = hard block. 0 = disabled. (Ops builds version separately from the customer app.)', def: '0' },
    { key: 'ops_recommended_build', label: 'Ops app — recommended build (SOFT update)', hint: 'Ops-app build to nudge toward with a dismissible prompt. 0 = disabled.', def: '0' },
    { key: 'ops_android_package_name', label: 'Ops app — Android package', hint: 'Play Store package id for the ops Update button', def: 'in.pezvo.pezvo_operations', type: 'text' },
    { key: 'ops_ios_app_store_id', label: 'Ops app — iOS App Store ID', hint: 'Numeric App Store ID for the ops Update button (if distributed on iOS)', def: '', type: 'text' },
    { key: 'ios_app_store_id', label: 'iOS App Store ID', hint: 'Numeric App Store ID for the Update button (set after App Store launch)', def: '', type: 'text' },
    { key: 'android_package_name', label: 'Android package name', hint: 'Play Store package id for the Update button', def: 'com.pezvo.pezvo_app', type: 'text' },
    { key: 'pickup_reminder_enabled', label: 'Pickup reminders — enabled', hint: 'true/false. Reminds the operator/rider at T-30/15/5 before a pickup slot, rings + auto-assigns when overdue, and escalates to the telecaller.', def: 'true', type: 'text' },
    { key: 'pickup_reminder_overdue_interval_min', label: 'Pickup reminders — overdue repeat (min)', hint: 'How often (minutes) to re-ring an overdue pickup until it is collected.', def: '5' },
    { key: 'pickup_reminder_escalation_threshold', label: 'Pickup reminders — escalate after N overdue rings', hint: 'Number of ignored overdue rounds before it escalates to the telecaller/admin.', def: '3' },
  ];

  // Write-only secrets. The raw value never loads into the input; the server
  // only ever returns a masked hint (e.g. "••••ab12"). We send a value only
  // when the admin types a new one, so re-saving never wipes the stored key.
  readonly secretFields: Field[] = [
    { key: 'secret_anthropic_api_key', label: 'Anthropic API key', hint: 'Server-side key for the AI booking assistant (Claude). Stored encrypted-at-rest in the DB, never sent to the mobile apps. Paste a new key to replace the existing one.', def: '', type: 'text' },
  ];

  // Golden hour (AppConfig golden_hour_enabled: bool, golden_hour_coins: int).
  // Defaults mirror the API: enabled unless explicitly "false", 20 coins.
  goldenHourEnabled = true;
  goldenHourCoins: number | null = 20;

  // Customer app extras (public AppConfig keys read by the customer app).
  extras = {
    savingsJarEnabled: true,
    festiveEnabled: false,
    festiveTitle: 'Festive wardrobe care',
    festiveSubtitle: 'Silks, sherwanis and lehengas cleaned with extra care',
    festiveCode: '',
    festiveStarts: '',
    festiveEnds: '',
    carePromiseEnabled: true,
    carePromiseTitle: 'Pezvo care promise',
    carePromiseText: 'Every item checked, cleaned with care and returned on time. Not happy? Free re-clean.',
    giftCardsEnabled: false,
    walletCouponExclusive: true,
  };

  model: Record<string, string> = {};
  secretModel: Record<string, string> = {};
  secretStatus: Record<string, string> = {}; // masked hint from the server

  constructor(private svc: SettingsService) {}

  ngOnInit(): void {
    this.svc.get().subscribe({
      next: (cfg: ConfigMap) => {
        for (const f of this.fields) {
          this.model[f.key] = cfg[f.key] ?? f.def;
        }
        for (const f of this.secretFields) {
          this.secretStatus[f.key] = cfg[f.key] ?? '';
          this.secretModel[f.key] = '';
        }
        this.goldenHourEnabled = (cfg['golden_hour_enabled'] ?? 'true').trim().toLowerCase() !== 'false';
        const coins = parseInt(cfg['golden_hour_coins'] ?? '20', 10);
        this.goldenHourCoins = Number.isFinite(coins) ? coins : 20;
        this.loadExtras(cfg);
        this.loading = false;
      },
      error: () => {
        for (const f of this.fields) {
          this.model[f.key] = f.def;
        }
        this.loading = false;
      },
    });
  }

  save(): void {
    this.savedMsg = '';
    this.errorMsg = '';
    this.saving = true;
    const coins = Number(this.goldenHourCoins);
    if (!Number.isInteger(coins) || coins < 0 || coins > 10000) {
      this.saving = false;
      this.errorMsg = 'Golden hour bonus coins must be a whole number between 0 and 10000.';
      return;
    }
    const extrasError = this.validateExtras();
    if (extrasError) {
      this.saving = false;
      this.errorMsg = extrasError;
      return;
    }
    const updates: ConfigMap = {};
    for (const f of this.fields) {
      updates[f.key] = `${this.model[f.key]}`;
    }
    updates['golden_hour_enabled'] = this.goldenHourEnabled ? 'true' : 'false';
    updates['golden_hour_coins'] = `${coins}`;
    Object.assign(updates, this.extrasUpdates());
    // Only include a secret when the admin actually typed a new value.
    for (const f of this.secretFields) {
      const v = (this.secretModel[f.key] || '').trim();
      if (v) updates[f.key] = v;
    }
    this.svc.save(updates).subscribe({
      next: (cfg: ConfigMap) => {
        this.saving = false;
        this.savedMsg = 'Saved — applies to new orders immediately.';
        // Refresh masked hints and clear the secret inputs after a successful save.
        for (const f of this.secretFields) {
          this.secretStatus[f.key] = cfg[f.key] ?? this.secretStatus[f.key] ?? '';
          this.secretModel[f.key] = '';
        }
      },
      error: (e) => {
        this.saving = false;
        this.errorMsg = e?.error?.message || 'Failed to save settings.';
      },
    });
  }

  private loadExtras(cfg: ConfigMap): void {
    const bool = (key: string, def: boolean) => {
      const v = (cfg[key] ?? '').trim().toLowerCase();
      return v === '' ? def : v === 'true';
    };
    const str = (key: string, def: string) => cfg[key] ?? def;
    const e = this.extras;
    e.savingsJarEnabled = bool('savings_jar_enabled', true);
    e.festiveEnabled = bool('festive_banner_enabled', false);
    e.festiveTitle = str('festive_banner_title', e.festiveTitle);
    e.festiveSubtitle = str('festive_banner_subtitle', e.festiveSubtitle);
    e.festiveCode = str('festive_banner_code', '');
    e.festiveStarts = str('festive_banner_starts', '');
    e.festiveEnds = str('festive_banner_ends', '');
    e.carePromiseEnabled = bool('care_promise_enabled', true);
    e.carePromiseTitle = str('care_promise_title', e.carePromiseTitle);
    e.carePromiseText = str('care_promise_text', e.carePromiseText);
    e.giftCardsEnabled = bool('gift_cards_enabled', false);
    e.walletCouponExclusive = bool('wallet_coupon_exclusive', true);
  }

  private validateExtras(): string {
    const e = this.extras;
    const iso = /^\d{4}-\d{2}-\d{2}$/;
    const starts = (e.festiveStarts || '').trim();
    const ends = (e.festiveEnds || '').trim();
    if ((starts && !iso.test(starts)) || (ends && !iso.test(ends)))
      return 'Festive banner dates must be valid dates (yyyy-mm-dd).';
    if (starts && ends && starts > ends)
      return 'Festive banner end date must be on or after the start date.';
    if (e.festiveEnabled && !(e.festiveTitle || '').trim())
      return 'Festive banner needs a title when it is switched on.';
    if (e.carePromiseEnabled && !(e.carePromiseText || '').trim())
      return 'Care promise needs some text when it is switched on.';
    return '';
  }

  private extrasUpdates(): ConfigMap {
    const e = this.extras;
    const b = (v: boolean) => (v ? 'true' : 'false');
    return {
      savings_jar_enabled: b(e.savingsJarEnabled),
      festive_banner_enabled: b(e.festiveEnabled),
      festive_banner_title: (e.festiveTitle || '').trim(),
      festive_banner_subtitle: (e.festiveSubtitle || '').trim(),
      festive_banner_code: (e.festiveCode || '').trim().toUpperCase(),
      festive_banner_starts: (e.festiveStarts || '').trim(),
      festive_banner_ends: (e.festiveEnds || '').trim(),
      care_promise_enabled: b(e.carePromiseEnabled),
      care_promise_title: (e.carePromiseTitle || '').trim(),
      care_promise_text: (e.carePromiseText || '').trim(),
      gift_cards_enabled: b(e.giftCardsEnabled),
      wallet_coupon_exclusive: b(e.walletCouponExclusive),
    };
  }
}
