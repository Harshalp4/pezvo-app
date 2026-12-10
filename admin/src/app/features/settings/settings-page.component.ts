import { Component, HostListener, OnInit, computed, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { SettingsService, ConfigMap } from './settings.service';

type FieldType = 'number' | 'text' | 'bool' | 'select' | 'textarea' | 'date';

interface Field {
  key: string;
  label: string;
  hint: string;
  def: string;
  type?: FieldType;
  /** Shown after the input, e.g. ₹, %, days. */
  unit?: string;
  /** Select options as [value, label]. */
  options?: [string, string][];
  /** Greyed out while this bool field is off. */
  dependsOn?: string;
  /** Wide input for longer text. */
  wide?: boolean;
  maxlength?: number;
}

interface Group {
  title?: string;
  note?: string;
  fields: Field[];
}

interface Section {
  id: string;
  area: string;
  title: string;
  blurb: string;
  groups: Group[];
}

const ON_OFF = 'bool' as const;

/**
 * One AppConfig key per field; everything is stored as a string. Grouped by
 * what a person is trying to change, one section visible at a time.
 */
const SECTIONS: Section[] = [
  // ── Daily operations ─────────────────────────────────────────────────────
  {
    id: 'shop', area: 'Operations',
    title: 'Shop & riders',
    blurb: 'How the shop receives clothes and how riders are reminded.',
    groups: [
      {
        fields: [
          { key: 'garment_tracking_mode', label: 'Barcode tag on every garment', type: 'select', options: [['off', 'Off: shop only counts items'], ['optional', 'Optional: staff choose per order'], ['required', 'Required: tag every order (recommended)']], hint: 'Tags are printed and scanned at the shop when an order is received (ops app → Start processing). Orders already tagged keep their tags if you switch this off.', def: 'off' },
          { key: 'pickup_reminder_enabled', label: 'Pickup reminders for riders', type: ON_OFF, hint: 'Rings the rider 30, 15 and 5 min before the slot. If late, re-rings and passes it to the next free rider.', def: 'true' },
          { key: 'pickup_reminder_overdue_interval_min', label: 'Re-ring a late pickup every', unit: 'min', hint: '', def: '5', dependsOn: 'pickup_reminder_enabled' },
          { key: 'pickup_reminder_escalation_threshold', label: 'Alert the admin after', unit: 'missed rings', hint: '', def: '3', dependsOn: 'pickup_reminder_enabled' },
          { key: 'lead_alert_emails', label: 'Email new enquiries to', type: 'text', wide: true, hint: 'Comma-separated emails. Blank = no emails.', def: '' },
        ],
      },
    ],
  },
  {
    id: 'turnaround', area: 'Operations',
    title: 'Delivery times',
    blurb: 'How long orders take. The customer app shows these numbers.',
    groups: [
      {
        fields: [
          { key: 'delivery_hours_standard', label: 'Standard orders back in', unit: 'hours', hint: 'Shown on Home, service pages and at checkout.', def: '48' },
          { key: 'delivery_hours_specialty', label: 'Shoes, bags and specialty items back in', unit: 'hours', hint: '', def: '72' },
          { key: 'delivery_hours_express', label: 'Express orders back in', unit: 'hours', hint: 'Express price is set in Money → Charges & GST.', def: '24' },
        ],
      },
    ],
  },
  {
    id: 'urgent', area: 'Operations',
    title: 'Urgent pickup',
    blurb: 'The "As soon as possible" pickup option at booking.',
    groups: [
      {
        fields: [
          { key: 'urgent_pickup_enabled', label: 'Offer urgent pickup', type: ON_OFF, hint: 'Shows "As soon as possible" at booking during the hours below.', def: 'true' },
          { key: 'urgent_pickup_fee', label: 'Urgent pickup fee', unit: '₹', hint: 'Added to the order. 0 = free.', def: '0', dependsOn: 'urgent_pickup_enabled' },
          { key: 'urgent_hours_open', label: 'Available from', unit: 'hour (0–23)', hint: 'e.g. 8 = 8 AM.', def: '8', dependsOn: 'urgent_pickup_enabled' },
          { key: 'urgent_hours_close', label: 'Available until', unit: 'hour (0–23)', hint: 'e.g. 21 = 9 PM.', def: '21', dependsOn: 'urgent_pickup_enabled' },
        ],
      },
    ],
  },

  // ── Money ────────────────────────────────────────────────────────────────
  {
    id: 'charges', area: 'Money',
    title: 'Charges & GST',
    blurb: 'Extra charges, discounts and tax on every bill.',
    groups: [
      {
        fields: [
          { key: 'express_charge_percent', label: 'Express delivery charge', unit: '% of bill', hint: '0 = express is free.', def: '0' },
          { key: 'min_order_value', label: 'Minimum order value', unit: '₹', hint: 'Smaller orders are charged this amount. 0 = no minimum.', def: '0' },
          { key: 'student_discount_percent', label: 'Student discount', unit: '%', hint: 'For verified students. Counts as the order’s one offer.', def: '20' },
          { key: 'tax_enabled', label: 'Charge GST', type: ON_OFF, hint: 'Off = plain bill with no tax.', def: 'false' },
          { key: 'tax_percent', label: 'GST rate', unit: '%', hint: 'Split as CGST + SGST. Confirm with your CA.', def: '0', dependsOn: 'tax_enabled' },
        ],
      },
    ],
  },
  {
    id: 'invoice', area: 'Money',
    title: 'Invoice & UPI',
    blurb: 'What prints on invoices and where UPI payments go.',
    groups: [
      {
        fields: [
          { key: 'invoice_business_name', label: 'Legal business name', type: 'text', wide: true, hint: 'Shown on invoices.', def: 'Bit2sky India Pvt Ltd' },
          { key: 'gstin', label: 'GSTIN', type: 'text', hint: 'Blank if not registered.', def: '' },
          { key: 'invoice_prefix', label: 'Invoice number prefix', type: 'text', hint: 'e.g. PEZVO → PEZVO/25-26/0042.', def: 'PEZVO' },
          { key: 'upi_vpa', label: 'UPI ID', type: 'text', hint: 'e.g. pezvo@okhdfcbank. Blank hides the UPI button.', def: '' },
          { key: 'upi_payee_name', label: 'UPI payee name', type: 'text', hint: 'Shown in the customer’s UPI app.', def: 'Pezvo' },
        ],
      },
    ],
  },
  {
    id: 'wallet', area: 'Money',
    title: 'Wallet',
    blurb: 'Welcome money and how much of a bill the wallet can pay.',
    groups: [
      {
        note: 'The wallet is used on the final bill. For rider-counts orders that is at pickup.',
        fields: [
          { key: 'welcome_wallet_amount', label: 'Welcome money for new customers', unit: '₹', hint: 'Added at sign-up and shown in the welcome popup. 0 = stop.', def: '300' },
          { key: 'welcome_wallet_expiry_days', label: 'Welcome money expires after', unit: 'days', hint: '0 = never.', def: '90' },
          { key: 'wallet_max_percent_per_order', label: 'Wallet pays up to', unit: '% of items', hint: '0 = no % limit.', def: '20' },
          { key: 'wallet_max_rupees_per_order', label: 'Wallet pays at most', unit: '₹ per order', hint: '0 = no ₹ limit.', def: '75' },
          { key: 'wallet_coupon_exclusive', label: 'Coupon or wallet, not both', type: ON_OFF, hint: 'On: one order uses either a coupon or the wallet. Off: coupon first, then wallet.', def: 'true' },
          { key: 'gift_cards_enabled', label: 'Gift cards', type: ON_OFF, hint: 'Customers can redeem gift card codes (Marketing → Gift cards) into their wallet.', def: 'false' },
        ],
      },
    ],
  },

  // ── Rewards ──────────────────────────────────────────────────────────────
  {
    id: 'coins', area: 'Rewards',
    title: 'Coins & referral',
    blurb: 'Coins customers earn and spend, and the share & earn bonus.',
    groups: [
      {
        fields: [
          { key: 'coin_earn_percent', label: 'Coins earned', unit: '% of bill', hint: 'Credited after delivery.', def: '1' },
          { key: 'coins_per_rupee', label: 'Coins per ₹1', unit: 'coins', hint: '10 = one coin is worth ₹0.10.', def: '10' },
          { key: 'max_coin_redemption_percent', label: 'Coins can pay up to', unit: '% of bill', hint: 'Works on top of any offer.', def: '10' },
          { key: 'referral_bonus_coins', label: 'Share & earn bonus', unit: 'coins each', hint: 'Both people get it after the friend’s first delivered order.', def: '500' },
          { key: 'golden_hour_enabled', label: 'Golden hour', type: ON_OFF, hint: 'One pickup slot a day earns bonus coins.', def: 'true' },
          { key: 'golden_hour_coins', label: 'Golden hour bonus', unit: 'coins', hint: 'Whole number, 0–10000.', def: '20', dependsOn: 'golden_hour_enabled' },
        ],
      },
    ],
  },
  {
    id: 'loyalty', area: 'Rewards',
    title: 'Free order card',
    blurb: 'The stamp card: every Nth delivered order earns a free order.',
    groups: [
      {
        fields: [
          { key: 'loyalty_free_order_enabled', label: 'Run the stamp card', type: ON_OFF, hint: 'Off stops new free orders. Ones already given stay valid.', def: 'true' },
          { key: 'loyalty_orders_needed', label: 'Orders needed', unit: 'orders', hint: '5 = the 6th order is free.', def: '5', dependsOn: 'loyalty_free_order_enabled' },
          { key: 'loyalty_min_order_amount', label: 'Order must be at least', unit: '₹', hint: 'Smaller orders don’t earn a stamp.', def: '300', dependsOn: 'loyalty_free_order_enabled' },
          { key: 'loyalty_window_days', label: 'Stamps last', unit: 'days', hint: '', def: '60', dependsOn: 'loyalty_free_order_enabled' },
          { key: 'loyalty_reward_cap', label: 'Free order worth up to', unit: '₹', hint: 'Given as a personal coupon.', def: '300', dependsOn: 'loyalty_free_order_enabled' },
          { key: 'loyalty_reward_valid_days', label: 'Free order valid for', unit: 'days', hint: '', def: '30', dependsOn: 'loyalty_free_order_enabled' },
        ],
      },
    ],
  },

  // ── Customer app ─────────────────────────────────────────────────────────
  {
    id: 'home', area: 'Customer app',
    title: 'Home cards',
    blurb: 'Cards on the app Home screen.',
    groups: [
      {
        fields: [
          { key: 'home_active_order_with_banner', label: 'Active-order card when a banner is live', type: 'select', options: [['hide', 'Hide it (banner replaces it)'], ['below', 'Show it below the banner'], ['above', 'Keep it above the banner']], hint: '', def: 'hide' },
          { key: 'savings_jar_enabled', label: 'Savings jar', type: ON_OFF, hint: 'Shows how much the customer has saved.', def: 'true' },
          { key: 'care_promise_enabled', label: 'Care promise card', type: ON_OFF, hint: '', def: 'true' },
          { key: 'care_promise_title', label: 'Care promise title', type: 'text', wide: true, maxlength: 80, hint: '', def: 'Pezvo care promise', dependsOn: 'care_promise_enabled' },
          { key: 'care_promise_text', label: 'Care promise text', type: 'textarea', maxlength: 400, hint: '', def: 'Every item checked, cleaned with care and returned on time. Not happy? Free re-clean.', dependsOn: 'care_promise_enabled' },
        ],
      },
    ],
  },
  {
    id: 'ribbon', area: 'Customer app',
    title: 'Rewards ribbon',
    blurb: 'The gold bar at the bottom of Home, above the tab bar.',
    groups: [
      {
        fields: [
          { key: 'home_rewards_ribbon_enabled', label: 'Show the rewards ribbon', type: ON_OFF, hint: 'Shows a waiting scratch card, today’s spin, or the text below.', def: 'true' },
          { key: 'home_ribbon_scratch_text', label: 'When a scratch card is waiting', type: 'text', wide: true, hint: '{n} becomes how many cards.', def: 'You have {n} scratch card(s) waiting', dependsOn: 'home_rewards_ribbon_enabled' },
          { key: 'home_ribbon_spin_text', label: 'When today’s spin is ready', type: 'text', wide: true, hint: 'Don’t type prizes here; the wheel shows them.', def: 'Your daily spin is ready', dependsOn: 'home_rewards_ribbon_enabled' },
          { key: 'home_ribbon_text', label: 'Otherwise', type: 'text', wide: true, hint: '{free_order} becomes e.g. “6th” from Rewards → Free order card. Blank hides the ribbon when there’s no spin or card.', def: 'Games, coins and your free {free_order} order', dependsOn: 'home_rewards_ribbon_enabled' },
        ],
      },
    ],
  },
  {
    id: 'festive', area: 'Customer app',
    title: 'Festive banner',
    blurb: 'A seasonal banner in the app, with an optional coupon.',
    groups: [
      {
        fields: [
          { key: 'festive_banner_enabled', label: 'Show the festive banner', type: ON_OFF, hint: 'Hidden outside the dates below, if set.', def: 'false' },
          { key: 'festive_banner_title', label: 'Title', type: 'text', wide: true, maxlength: 80, hint: '', def: 'Festive wardrobe care', dependsOn: 'festive_banner_enabled' },
          { key: 'festive_banner_subtitle', label: 'Subtitle', type: 'text', wide: true, maxlength: 160, hint: '', def: 'Silks, sherwanis and lehengas cleaned with extra care', dependsOn: 'festive_banner_enabled' },
          { key: 'festive_banner_code', label: 'Coupon code', type: 'text', maxlength: 40, hint: 'An existing coupon. Optional.', def: '', dependsOn: 'festive_banner_enabled' },
          { key: 'festive_banner_starts', label: 'Starts', type: 'date', hint: 'Optional.', def: '', dependsOn: 'festive_banner_enabled' },
          { key: 'festive_banner_ends', label: 'Ends', type: 'date', hint: 'Optional.', def: '', dependsOn: 'festive_banner_enabled' },
        ],
      },
    ],
  },

  // ── Website ──────────────────────────────────────────────────────────────
  {
    id: 'festival', area: 'Website',
    title: 'Festival mode',
    blurb: 'Turn on a festival skin and ribbon on the website.',
    groups: [
      {
        fields: [
          { key: 'festival_skin', label: 'Website skin', type: 'select', options: [['none', 'Off'], ['ganeshotsav', 'Ganeshotsav'], ['navratri', 'Navratri'], ['diwali', 'Diwali'], ['christmas', 'Christmas'], ['holi', 'Holi'], ['generic', 'Generic festive']], hint: 'Switches itself off the day after the festival.', def: 'none' },
          { key: 'festival_name', label: 'Festival name', type: 'text', wide: true, hint: 'e.g. Ganeshotsav 2026.', def: '' },
          { key: 'festival_date', label: 'Festival date (IST)', type: 'date', hint: 'Countdown and book-by dates use this.', def: '' },
          { key: 'festival_start_date', label: 'Start showing from (IST)', type: 'date', hint: 'Blank = 14 days before.', def: '' },
          { key: 'festival_ribbon_text', label: 'Ribbon text', type: 'text', wide: true, hint: 'The last-pickup date is added automatically.', def: '' },
          { key: 'festival_slug', label: 'Landing page address', type: 'text', hint: 'e.g. ganpati → /festival/ganpati', def: '' },
        ],
      },
    ],
  },
  {
    id: 'festival-page', area: 'Website',
    title: 'Festival page',
    blurb: 'Headline, images and tips on the festival landing page.',
    groups: [
      {
        fields: [
          { key: 'festival_headline', label: 'Headline', type: 'text', wide: true, hint: 'Five words or fewer.', def: '' },
          { key: 'festival_subline', label: 'Support line', type: 'text', wide: true, hint: 'Only promise what checkout enforces.', def: '' },
          { key: 'festival_hero_image_url', label: 'Desktop image link', type: 'text', wide: true, hint: '1920×900, no text. Upload in Banners, paste the link. Blank = website banner.', def: '' },
          { key: 'festival_hero_image_mobile_url', label: 'Mobile image link', type: 'text', wide: true, hint: '1080×1080. Blank = desktop image.', def: '' },
          { key: 'festival_hero_video_url', label: 'Video link', type: 'text', wide: true, hint: 'Optional silent MP4, 6–10 s, under 8 MB.', def: '' },
          { key: 'festival_tips', label: 'Care tips (JSON list)', type: 'textarea', hint: 'Up to 6, e.g. ["Air zari sarees before storing"].', def: '' },
        ],
      },
    ],
  },

  // ── System ───────────────────────────────────────────────────────────────
  {
    id: 'versions', area: 'System',
    title: 'Customer app updates',
    blurb: 'Force or nudge customers onto a newer app build.',
    groups: [
      {
        fields: [
          { key: 'min_supported_build', label: 'Block builds older than', unit: 'build', hint: 'Forced update. 0 = off.', def: '0' },
          { key: 'recommended_build', label: 'Suggest update below', unit: 'build', hint: 'Dismissible prompt. 0 = off.', def: '0' },
          { key: 'android_package_name', label: 'Android package', type: 'text', hint: 'For the Update button.', def: 'com.pezvo.pezvo_app' },
          { key: 'ios_app_store_id', label: 'iOS App Store ID', type: 'text', hint: 'Set after App Store launch.', def: '' },
        ],
      },
    ],
  },
  {
    id: 'ops-versions', area: 'System',
    title: 'Ops app updates',
    blurb: 'Force or nudge staff onto a newer ops app build.',
    groups: [
      {
        fields: [
          { key: 'ops_min_supported_build', label: 'Block builds older than', unit: 'build', hint: 'Forced update. 0 = off. Ops builds are numbered separately.', def: '0' },
          { key: 'ops_recommended_build', label: 'Suggest update below', unit: 'build', hint: '0 = off.', def: '0' },
          { key: 'ops_android_package_name', label: 'Android package', type: 'text', hint: '', def: 'in.pezvo.pezvo_operations' },
          { key: 'ops_ios_app_store_id', label: 'iOS App Store ID', type: 'text', hint: 'If distributed on iOS.', def: '' },
        ],
      },
    ],
  },
  {
    id: 'integrations', area: 'System',
    title: 'Integrations',
    blurb: 'Outside services the apps use.',
    groups: [
      {
        title: 'Address map',
        note: 'Blank = free OpenStreetMap tiles (fine while traffic is small). For more traffic, paste a tile address from a map provider such as MapTiler. Changes reach the app without a new release.',
        fields: [
          { key: 'map_tile_url', label: 'Map tile address', type: 'text', wide: true, hint: 'Must start with https:// and contain {z}, {x} and {y}. Example: https://api.maptiler.com/maps/streets-v2/256/{z}/{x}/{y}.png?key=YOUR_KEY', def: '' },
          { key: 'map_tile_attribution', label: 'Map credit line', type: 'text', wide: true, hint: 'Shown on the map, as the provider asks. Blank = © OpenStreetMap contributors.', def: '' },
        ],
      },
    ],
  },
];

/** Rail headings, in order. */
const AREAS = ['Operations', 'Money', 'Rewards', 'Customer app', 'Website', 'System'];

/** Old section links (#orders etc.) still land somewhere sensible. */
const OLD_IDS: Record<string, string> = {
  orders: 'charges', operations: 'shop', billing: 'invoice',
};

@Component({
  selector: 'app-settings-page',
  standalone: true,
  imports: [CommonModule, FormsModule, RouterLink],
  template: `
    <div class="page">
      <header class="top">
        <div>
          <h1>Settings</h1>
          <p class="sub">Changes apply to new orders as soon as you save.</p>
        </div>
        <input class="search" type="search" placeholder="Find a setting…" aria-label="Find a setting"
          [ngModel]="query()" (ngModelChange)="query.set($event)" />
      </header>

      <p *ngIf="loading">Loading…</p>

      <div class="layout" *ngIf="!loading">
        <nav class="rail" aria-label="Settings sections">
          <div class="area" *ngFor="let a of areas">
            <div class="area-h">{{ a }}</div>
            <button *ngFor="let s of sectionsIn(a)" type="button" class="tab"
              [class.active]="!query() && active() === s.id" [attr.aria-current]="!query() && active() === s.id ? 'page' : null"
              (click)="open(s.id)">
              <span class="t">{{ s.title }}</span>
              <span class="dot" *ngIf="sectionDirty(s)" title="Unsaved changes" aria-label="unsaved changes"></span>
            </button>
          </div>
        </nav>

        <main class="panel">
          <ng-container *ngFor="let s of visibleSections(); trackBy: trackSection">
            <section class="sec">
              <h2>{{ s.title }}</h2>
              <p class="blurb">{{ s.blurb }}</p>

              <div class="callout" *ngIf="s.id === 'ribbon' && showRibbonCallout()">
                <div>
                  <b>Looking for the offer ribbon at the top of the app?</b>
                  <span>Offer ribbons (the gold bar and scrolling ticker on Home, Services and Summary) have their own page. Two or more live ribbons scroll as one ticker.</span>
                </div>
                <a routerLink="/offer-ribbons" class="btn ghost">Open Offer ribbons →</a>
              </div>

              <div class="group" *ngFor="let g of groupsFor(s)">
                <h3 *ngIf="g.title">{{ g.title }}</h3>
                <p class="note" *ngIf="g.note">{{ g.note }}</p>

                <div class="row" *ngFor="let f of g.fields; trackBy: trackKey" [class.off]="isOff(f)" [class.changed]="isChanged(f)">
                  <ng-container [ngSwitch]="f.type || 'number'">
                    <ng-container *ngSwitchCase="'bool'">
                      <div class="txt">
                        <label class="lbl" [attr.for]="f.key">{{ f.label }}</label>
                        <span class="hint" *ngIf="f.hint">{{ f.hint }}</span>
                      </div>
                      <label class="switch">
                        <input type="checkbox" role="switch" [id]="f.key" [checked]="bool(f.key)" (change)="setBool(f.key, $any($event.target).checked)" />
                        <span class="track"><span class="knob"></span></span>
                        <span class="state">{{ bool(f.key) ? 'On' : 'Off' }}</span>
                      </label>
                    </ng-container>

                    <ng-container *ngSwitchDefault>
                      <div class="txt">
                        <label class="lbl" [attr.for]="f.key">{{ f.label }}</label>
                        <span class="hint" *ngIf="f.hint">{{ f.hint }}</span>
                      </div>
                      <div class="ctl" [class.wide]="f.wide || f.type === 'textarea'">
                        <select *ngIf="f.type === 'select'" [id]="f.key" [(ngModel)]="model[f.key]" [disabled]="isOff(f)">
                          <option *ngFor="let o of f.options" [value]="o[0]">{{ o[1] }}</option>
                        </select>
                        <textarea *ngIf="f.type === 'textarea'" [id]="f.key" rows="3" [attr.maxlength]="f.maxlength || null"
                          [(ngModel)]="model[f.key]" [disabled]="isOff(f)"></textarea>
                        <input *ngIf="f.type !== 'select' && f.type !== 'textarea'" [id]="f.key"
                          [type]="f.type === 'date' ? 'date' : (f.type === 'text' ? 'text' : 'number')"
                          [attr.maxlength]="f.maxlength || null" [(ngModel)]="model[f.key]" [disabled]="isOff(f)" />
                        <span class="unit" *ngIf="f.unit">{{ f.unit }}</span>
                      </div>
                    </ng-container>
                  </ng-container>
                </div>
              </div>

              <div class="group" *ngIf="s.id === 'integrations' && secretMatches()">
                <div class="row" *ngFor="let f of secretFields">
                  <div class="txt">
                    <label class="lbl" [attr.for]="f.key">{{ f.label }}</label>
                    <span class="hint">{{ f.hint }}</span>
                  </div>
                  <div class="ctl wide">
                    <input [id]="f.key" type="password" autocomplete="off"
                      [placeholder]="secretStatus[f.key] ? 'Saved (' + secretStatus[f.key] + ') — paste a new key to replace' : 'Not set — paste a key to enable'"
                      [(ngModel)]="secretModel[f.key]" />
                  </div>
                </div>
              </div>
            </section>
          </ng-container>

          <p class="empty" *ngIf="query() && visibleSections().length === 0">No setting matches “{{ query() }}”.</p>
        </main>
      </div>

      <div class="savebar" *ngIf="!loading" [class.show]="dirtyCount() > 0 || savedMsg || errorMsg">
        <span class="status" role="status">
          <span class="err" *ngIf="errorMsg">{{ errorMsg }}</span>
          <span class="ok" *ngIf="!errorMsg && savedMsg && dirtyCount() === 0">{{ savedMsg }}</span>
          <span *ngIf="!errorMsg && dirtyCount() > 0">{{ dirtyCount() }} unsaved {{ dirtyCount() === 1 ? 'change' : 'changes' }}</span>
        </span>
        <button class="btn ghost" type="button" (click)="discard()" [disabled]="saving || dirtyCount() === 0">Discard</button>
        <button class="btn primary" type="button" (click)="save()" [disabled]="saving || dirtyCount() === 0">{{ saving ? 'Saving…' : 'Save changes' }}</button>
      </div>
    </div>
  `,
  styles: [
    `
      :host { --ink: #1f2937; --muted: #5b6472; --line: #e5e7eb; --teal: #044f60; --soft: #f4f8f9; }
      .page { padding: 24px 24px 96px; max-width: 1180px; }
      .top { display: flex; align-items: flex-end; justify-content: space-between; gap: 16px; flex-wrap: wrap; margin-bottom: 18px; }
      h1 { margin: 0 0 4px; font-size: 24px; }
      .sub { margin: 0; opacity: .75; }
      .search { width: 280px; max-width: 100%; padding: 10px 12px; border-radius: 10px; border: 1px solid #cfd6dc; font-size: 14px; }
      .layout { display: grid; grid-template-columns: 220px 1fr; gap: 20px; align-items: start; }
      .rail { position: sticky; top: 16px; display: flex; flex-direction: column; gap: 4px; background: #fff; border: 1px solid var(--line); border-radius: 14px; padding: 8px; }
      .area + .area { margin-top: 6px; padding-top: 6px; border-top: 1px solid var(--line); }
      .area-h { font-size: 11px; font-weight: 700; text-transform: uppercase; letter-spacing: .06em; color: var(--muted); padding: 6px 12px 4px; }
      .tab { width: 100%; display: flex; align-items: center; justify-content: space-between; gap: 8px; min-height: 40px; padding: 0 12px; border: 0; border-radius: 10px;
        background: transparent; color: var(--ink); font: inherit; font-size: 14px; font-weight: 600; text-align: left; cursor: pointer; }
      .tab:hover { background: var(--soft); }
      .tab.active { background: var(--teal); color: #fff; }
      .tab:focus-visible, .btn:focus-visible, input:focus-visible, select:focus-visible, textarea:focus-visible { outline: 3px solid #9fd3dc; outline-offset: 1px; }
      .dot { width: 8px; height: 8px; border-radius: 50%; background: #d4a35b; flex: none; }
      .panel { display: flex; flex-direction: column; gap: 16px; min-width: 0; }
      .sec { background: #fff; color: var(--ink); border: 1px solid var(--line); border-radius: 14px; padding: 20px 22px; }
      h2 { margin: 0; font-size: 18px; }
      .blurb { margin: 4px 0 8px; color: var(--muted); font-size: 14px; }
      .group { border-top: 1px solid var(--line); margin-top: 12px; padding-top: 4px; }
      .group:first-of-type { border-top: 0; }
      h3 { margin: 14px 0 2px; font-size: 13px; text-transform: uppercase; letter-spacing: .05em; color: var(--teal); }
      .note { margin: 4px 0 4px; font-size: 13px; color: var(--muted); background: var(--soft); border-radius: 8px; padding: 8px 10px; }
      .row { display: grid; grid-template-columns: minmax(0, 1fr) auto; gap: 8px 20px; align-items: center; padding: 12px 0; border-bottom: 1px dashed #eef0f2; }
      .row:last-child { border-bottom: 0; }
      .row.off .txt, .row.off .ctl { opacity: .45; }
      .row.changed .lbl::after { content: '●'; color: #d4a35b; font-size: 10px; margin-left: 6px; vertical-align: middle; }
      .txt { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
      .lbl { font-size: 14px; font-weight: 600; color: var(--ink); }
      .hint { font-size: 12.5px; color: var(--muted); line-height: 1.4; }
      .ctl { display: flex; align-items: center; gap: 8px; justify-self: end; }
      .ctl.wide { grid-column: 1 / -1; justify-self: stretch; }
      .ctl input, .ctl select, .ctl textarea { padding: 9px 11px; border: 1px solid #cfd6dc; border-radius: 8px; font: inherit; font-size: 14px; color: var(--ink); background: #fff; }
      .ctl input[type=number] { width: 110px; text-align: right; }
      .ctl input[type=text] { width: 240px; }
      .ctl select { width: 320px; max-width: 100%; }
      .ctl.wide input, .ctl.wide textarea { width: 100%; max-width: 640px; }
      .ctl textarea { resize: vertical; }
      .unit { font-size: 13px; color: var(--muted); white-space: nowrap; min-width: 116px; }
      .ctl.wide .unit { min-width: 0; }
      .switch { display: inline-flex; align-items: center; gap: 10px; cursor: pointer; justify-self: end; min-height: 44px; }
      .switch input { position: absolute; opacity: 0; width: 1px; height: 1px; }
      .track { width: 44px; height: 26px; border-radius: 13px; background: #cfd6dc; position: relative; transition: background .15s; }
      .knob { position: absolute; top: 3px; left: 3px; width: 20px; height: 20px; border-radius: 50%; background: #fff; box-shadow: 0 1px 3px rgba(0,0,0,.25); transition: transform .15s; }
      .switch input:checked + .track { background: var(--teal); }
      .switch input:checked + .track .knob { transform: translateX(18px); }
      .switch input:focus-visible + .track { outline: 3px solid #9fd3dc; outline-offset: 2px; }
      .state { font-size: 13px; font-weight: 600; width: 26px; color: var(--muted); }
      .callout { display: flex; align-items: center; justify-content: space-between; gap: 14px; flex-wrap: wrap; background: #fbf5ea; border: 1px solid #ecd9b5; border-radius: 12px; padding: 12px 14px; margin: 8px 0 4px; }
      .callout div { display: flex; flex-direction: column; gap: 2px; font-size: 13px; color: #5c4216; max-width: 560px; }
      .callout b { font-size: 14px; color: #3d2c0e; }
      .btn { min-height: 40px; padding: 0 16px; border-radius: 10px; font: inherit; font-weight: 600; cursor: pointer; border: 1px solid transparent; text-decoration: none; display: inline-flex; align-items: center; }
      .btn.primary { background: var(--teal); color: #fff; }
      .btn.ghost { background: #fff; color: var(--teal); border-color: #b9cdd2; }
      .btn:disabled { opacity: .5; cursor: default; }
      .savebar { position: fixed; left: 50%; bottom: 16px; transform: translate(-50%, 140%); transition: transform .2s ease-out; z-index: 50;
        display: flex; align-items: center; gap: 10px; background: #fff; color: var(--ink); border: 1px solid var(--line); border-radius: 14px;
        padding: 10px 12px 10px 16px; box-shadow: 0 10px 30px rgba(0,0,0,.18); max-width: calc(100vw - 32px); }
      .savebar.show { transform: translate(-50%, 0); }
      .status { font-size: 14px; min-width: 150px; }
      .ok { color: #1f6f43; } .err { color: #b42318; }
      .empty { opacity: .8; }
      @media (max-width: 860px) {
        .layout { grid-template-columns: 1fr; }
        .rail { position: static; }
        .area { display: flex; flex-wrap: wrap; gap: 4px; }
        .area-h { width: 100%; }
        .tab { width: auto; }
        .tab { min-height: 40px; }
        .row { grid-template-columns: 1fr; }
        .ctl, .switch { justify-self: start; }
      }
      @media (prefers-reduced-motion: reduce) { .savebar, .track, .knob { transition: none; } }
    `,
  ],
})
export class SettingsPageComponent implements OnInit {
  readonly sections = SECTIONS;
  readonly areas = AREAS;
  sectionsIn(a: string) { return SECTIONS.filter(s => s.area === a); }
  private readonly allFields: Field[] = SECTIONS.flatMap(s => s.groups.flatMap(g => g.fields));
  private readonly byKey = new Map(this.allFields.map(f => [f.key, f] as const));

  loading = true;
  saving = false;
  savedMsg = '';
  errorMsg = '';

  readonly active = signal<string>(this.initialSection());
  readonly query = signal('');
  /** Bumped on every edit so dirty counts recompute. */
  private readonly rev = signal(0);

  // Write-only secrets. The raw value never loads into the input; the server
  // only ever returns a masked hint (e.g. "••••ab12"). We send a value only
  // when the admin types a new one, so re-saving never wipes the stored key.
  readonly secretFields: Field[] = [
    { key: 'secret_anthropic_api_key', label: 'Anthropic API key', hint: 'For the AI booking assistant (Claude). Stored encrypted, never sent to the apps. Paste a new key to replace the saved one.', def: '', type: 'text' },
  ];

  model: Record<string, string> = {};
  private saved: Record<string, string> = {};
  secretModel: Record<string, string> = {};
  secretStatus: Record<string, string> = {};

  readonly visibleSections = computed(() => {
    const q = this.query().trim().toLowerCase();
    if (!q) return this.sections.filter(s => s.id === this.active());
    return this.sections.filter(s =>
      s.groups.some(g => g.fields.some(f => this.matches(f, q))) ||
      (s.id === 'integrations' && this.secretMatches()));
  });

  readonly dirtyCount = computed(() => {
    this.rev();
    return this.allFields.filter(f => this.isChanged(f)).length +
      this.secretFields.filter(f => (this.secretModel[f.key] || '').trim()).length;
  });

  constructor(private svc: SettingsService) {}

  /** ngModel writes straight into `model`; any input/change marks the page dirty. */
  @HostListener('input') @HostListener('change') onEdit() {
    this.rev.update(v => v + 1);
    if (this.savedMsg) this.savedMsg = '';
  }

  @HostListener('window:hashchange') onHash() {
    const id = this.initialSection();
    if (id !== this.active()) { this.query.set(''); this.active.set(id); }
  }

  @HostListener('window:beforeunload', ['$event'])
  warnUnsaved(e: BeforeUnloadEvent) {
    if (this.dirtyCount() > 0) e.preventDefault();
  }

  ngOnInit(): void {
    this.svc.get().subscribe({
      next: (cfg: ConfigMap) => this.applyLoaded(cfg),
      error: () => this.applyLoaded({}),
    });
  }

  private applyLoaded(cfg: ConfigMap) {
    for (const f of this.allFields) {
      const raw = cfg[f.key];
      let v = raw == null || (f.type === 'bool' && raw.trim() === '') ? f.def : raw;
      if (f.type === 'bool') v = v.trim().toLowerCase() === 'true' ? 'true' : 'false';
      if (f.type === 'select') {
        v = v.trim().toLowerCase();
        if (!f.options!.some(o => o[0] === v)) v = f.def;
      }
      this.model[f.key] = v;
    }
    // Golden hour was "on unless explicitly false"; keep that meaning.
    const gh = (cfg['golden_hour_enabled'] ?? '').trim().toLowerCase();
    this.model['golden_hour_enabled'] = gh === 'false' ? 'false' : 'true';
    for (const f of this.secretFields) {
      this.secretStatus[f.key] = cfg[f.key] ?? '';
      this.secretModel[f.key] = '';
    }
    this.saved = { ...this.model };
    this.loading = false;
    this.rev.update(v => v + 1);
  }

  open(id: string) {
    this.query.set('');
    this.active.set(id);
    // Full path: a bare '#id' resolves against <base href="/"> and drops /settings.
    try { history.replaceState(history.state, '', location.pathname + location.search + '#' + id); } catch {}
  }

  private initialSection(): string {
    let h = (typeof location !== 'undefined' ? location.hash : '').replace('#', '');
    h = OLD_IDS[h] ?? h;
    return SECTIONS.some(s => s.id === h) ? h : SECTIONS[0].id;
  }

  /**
   * Filtered groups per section, computed once per query. Returning fresh
   * arrays from a template call would re-create every input on each change
   * detection, and ngModel's async write would loop forever.
   */
  private readonly filteredGroups = computed(() => {
    const q = this.query().trim().toLowerCase();
    const out: Record<string, Group[]> = {};
    for (const s of SECTIONS) {
      out[s.id] = !q ? s.groups : s.groups
        .map(g => ({ ...g, fields: g.fields.filter(f => this.matches(f, q)) }))
        .filter(g => g.fields.length > 0);
    }
    return out;
  });

  groupsFor(s: Section): Group[] {
    return this.filteredGroups()[s.id];
  }

  /** The Offer ribbons pointer: on the Home section, or when searching for it. */
  readonly showRibbonCallout = computed(() => {
    const q = this.query().trim().toLowerCase();
    return !q || /ribbon|offer|ticker|banner|scroll/.test(q);
  });

  trackKey = (_: number, f: Field) => f.key;
  trackSection = (_: number, s: Section) => s.id;

  private matches(f: Field, q: string) {
    return `${f.label} ${f.hint} ${f.key}`.toLowerCase().includes(q);
  }

  secretMatches() {
    const q = this.query().trim().toLowerCase();
    return !q || this.secretFields.some(f => this.matches(f, q)) || 'integrations api key'.includes(q);
  }

  bool(key: string) { return this.model[key] === 'true'; }

  setBool(key: string, on: boolean) {
    this.model[key] = on ? 'true' : 'false';
    this.rev.update(v => v + 1);
  }

  isOff(f: Field) { return !!f.dependsOn && !this.bool(f.dependsOn); }

  isChanged(f: Field) { return `${this.model[f.key] ?? ''}` !== `${this.saved[f.key] ?? ''}`; }

  sectionDirty(s: Section) {
    this.rev();
    return s.groups.some(g => g.fields.some(f => this.isChanged(f))) ||
      (s.id === 'integrations' && this.secretFields.some(f => (this.secretModel[f.key] || '').trim()));
  }

  discard() {
    this.model = { ...this.saved };
    for (const f of this.secretFields) this.secretModel[f.key] = '';
    this.errorMsg = '';
    this.rev.update(v => v + 1);
  }

  private validate(): { msg: string; key: string } | null {
    const m = this.model;
    const coins = Number(m['golden_hour_coins']);
    if (!Number.isInteger(coins) || coins < 0 || coins > 10000)
      return { msg: 'Golden hour bonus coins must be a whole number between 0 and 10000.', key: 'golden_hour_coins' };
    for (const f of this.allFields) {
      if ((f.type ?? 'number') === 'number' && `${m[f.key]}`.trim() !== '' && !Number.isFinite(Number(m[f.key])))
        return { msg: `${f.label} must be a number.`, key: f.key };
    }
    const tiles = (m['map_tile_url'] || '').trim();
    if (tiles && !(tiles.startsWith('https://') && ['{z}', '{x}', '{y}'].every(t => tiles.includes(t))))
      return { msg: 'Map tile address must start with https:// and contain {z}, {x} and {y}.', key: 'map_tile_url' };
    const starts = (m['festive_banner_starts'] || '').trim();
    const ends = (m['festive_banner_ends'] || '').trim();
    if (starts && ends && starts > ends)
      return { msg: 'Festive banner end date must be on or after the start date.', key: 'festive_banner_ends' };
    if (this.bool('festive_banner_enabled') && !(m['festive_banner_title'] || '').trim())
      return { msg: 'The festive banner needs a title while it is switched on.', key: 'festive_banner_title' };
    if (this.bool('care_promise_enabled') && !(m['care_promise_text'] || '').trim())
      return { msg: 'The care promise needs some text while it is switched on.', key: 'care_promise_text' };
    return null;
  }

  save(): void {
    this.savedMsg = '';
    this.errorMsg = '';
    const bad = this.validate();
    if (bad) {
      this.errorMsg = bad.msg;
      const sec = SECTIONS.find(s => s.groups.some(g => g.fields.some(f => f.key === bad.key)));
      if (sec) this.open(sec.id);
      setTimeout(() => document.getElementById(bad.key)?.focus(), 0);
      return;
    }
    this.saving = true;
    const updates: ConfigMap = {};
    for (const f of this.allFields) {
      let v = `${this.model[f.key] ?? ''}`.trim();
      if (f.key === 'festive_banner_code') v = v.toUpperCase();
      updates[f.key] = v;
    }
    for (const f of this.secretFields) {
      const v = (this.secretModel[f.key] || '').trim();
      if (v) updates[f.key] = v;
    }
    this.svc.save(updates).subscribe({
      next: (cfg: ConfigMap) => {
        this.saving = false;
        for (const f of this.allFields) this.model[f.key] = updates[f.key];
        this.saved = { ...this.model };
        for (const f of this.secretFields) {
          this.secretStatus[f.key] = cfg[f.key] ?? this.secretStatus[f.key] ?? '';
          this.secretModel[f.key] = '';
        }
        this.savedMsg = 'Saved. New orders use these settings now.';
        this.rev.update(v => v + 1);
      },
      error: (e) => {
        this.saving = false;
        this.errorMsg = e?.error?.message || 'Could not save. Check your connection and try again.';
      },
    });
  }
}
