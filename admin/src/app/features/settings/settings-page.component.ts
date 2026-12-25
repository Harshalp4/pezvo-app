import { Component, HostListener, OnInit, computed, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import { CatalogService } from '../catalog/catalog.service';
import { SettingsService, ConfigMap } from './settings.service';
import { BrandLogoCardComponent } from './brand-logo-card.component';
import { CoinConversionCardComponent } from './coin-conversion-card.component';
import { PermissionsService } from '../../core/permissions.service';

const ALARMS_SECTION = 'alarms';

type FieldType = 'number' | 'text' | 'bool' | 'select' | 'textarea' | 'date';

/** Where a setting takes effect, shown as a coloured chip. */
type Where = 'Customer app' | 'Ops app' | 'Website' | 'Bills & invoices' | 'Admin';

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
  /** Textarea height in lines (default 3). */
  rows?: number;
  /** Where this one setting shows, when it differs from its tab. */
  shows?: Where[];
}

interface Group {
  title?: string;
  note?: string;
  /** Bullet lines explaining choices, shown above the fields. */
  explain?: [string, string][];
  fields: Field[];
}

interface Section {
  id: string;
  area: string;
  title: string;
  /** One sentence: what this tab controls. */
  blurb: string;
  /** Where these settings take effect. */
  shows: Where[];
  groups: Group[];
  /** A pointer card to another admin page instead of fields. */
  link?: 'care-levels' | 'brand-logo';
}

const ON_OFF = 'bool' as const;

/**
 * One AppConfig key per field; everything is stored as a string. Grouped by
 * WHERE the setting takes effect (shop, customer app, website…), one tab
 * visible at a time.
 */
const SECTIONS: Section[] = [
  // ── Shop & ops app ───────────────────────────────────────────────────────
  {
    id: 'barcode', area: 'Shop & ops app',
    title: 'Garment barcode tags',
    blurb: 'Whether the shop prints and scans a barcode tag for each garment when an order arrives, scans every tag again when packing it as Ready, and whether riders scan tags at delivery.',
    shows: ['Ops app'],
    groups: [
      {
        explain: [
          ['Off', 'No tags. The shop only counts the items in each order.'],
          ['Optional', 'When staff start processing an order in the ops app, they can choose to tag its garments or skip tags for that order.'],
          ['Required', 'Staff must print and scan a tag for every garment before the order can move into cleaning. Best for tracking every piece.'],
        ],
        note: 'Staff do this in the ops app (Shop work → Start processing). Before an order can be marked Ready, the shop scans every tag again to check nothing is missing. Orders that already have tags keep them if you switch this off.',
        fields: [
          { key: 'garment_tracking_mode', label: 'Barcode tag on every garment', type: 'select', options: [['off', 'Off: shop only counts items'], ['optional', 'Optional: staff choose per order'], ['required', 'Required: tag every order (recommended)']], hint: 'Pick Off, Optional or Required. See what each one means above.', def: 'off' },
          { key: 'garment_handover_check', label: 'Rider scans tags at delivery', type: 'select', options: [['off', 'Off: riders don’t scan at delivery'], ['optional', 'Optional: riders can scan tags at the door (recommended to start)'], ['required', 'Required: riders must scan every tag before completing delivery']], hint: 'Only for orders with garment tags. The shop always scans every tag before marking an order Ready.', def: 'optional' },
        ],
      },
    ],
  },
  {
    id: 'reminders', area: 'Shop & ops app',
    title: 'Rider pickup reminders',
    blurb: 'Automatic phone rings that remind riders about upcoming pickups, and what happens if they are late.',
    shows: ['Ops app'],
    groups: [
      {
        fields: [
          { key: 'pickup_reminder_enabled', label: 'Pickup reminders for riders', type: ON_OFF, hint: 'Rings the rider 30, 15 and 5 min before the slot. If late, re-rings and passes it to the next free rider.', def: 'true' },
          { key: 'pickup_reminder_overdue_interval_min', label: 'Re-ring a late pickup every', unit: 'min', hint: 'How often the rider’s phone rings again once the pickup is late.', def: '5', dependsOn: 'pickup_reminder_enabled' },
          { key: 'pickup_reminder_escalation_threshold', label: 'Alert the admin after', unit: 'missed rings', hint: 'After this many unanswered rings, the admin is told.', def: '3', dependsOn: 'pickup_reminder_enabled', shows: ['Ops app', 'Admin'] },
        ],
      },
      {
        title: 'When nobody accepts a new pickup',
        fields: [
          { key: 'pickup_escalation_minutes', label: 'Alert after', unit: 'min', hint: 'Alert operators and admins when nobody accepts a new pickup for this many minutes. 0 = off.', def: '5', shows: ['Ops app', 'Admin'] },
          { key: 'ops_alert_emails', label: 'Also email', type: 'text', wide: true, hint: 'Also email these when nobody accepts a pickup. Blank = use the new-enquiry emails.', def: '', shows: ['Admin'] },
        ],
      },
    ],
  },
  {
    id: 'alarms', area: 'Shop & ops app',
    title: 'Alarms & test orders',
    blurb: 'When ops phones stay quiet: quiet hours at night, and how test orders ring. Staff with the “Stop alarm for an order” permission can also silence one order from the order page or the ops app.',
    shows: ['Ops app'],
    groups: [
      {
        title: 'Quiet hours (alarm off at night)',
        note: 'During quiet hours the ops app still shows every alert with full details, but it does not ring, vibrate or take over the screen. Staff can also set their own quiet hours on their phone (Account → Alarm sound). The Test alarm button always rings.',
        fields: [
          { key: 'alarm_quiet_enabled', label: 'Quiet hours', type: ON_OFF, hint: 'Turn off the alarm sound between the times below, for every ops phone.', def: 'false' },
          { key: 'alarm_quiet_start', label: 'Quiet from', type: 'text', maxlength: 5, hint: '24-hour time, e.g. 22:00.', def: '22:00', dependsOn: 'alarm_quiet_enabled' },
          { key: 'alarm_quiet_end', label: 'Quiet until', type: 'text', maxlength: 5, hint: '24-hour time, e.g. 07:00. Can be the next morning.', def: '07:00', dependsOn: 'alarm_quiet_enabled' },
          { key: 'alarm_quiet_allow_urgent', label: 'Urgent and Express still ring', type: ON_OFF, hint: 'Urgent / Express pickups (and urgent pickups nobody accepted) ring even in quiet hours.', def: 'true', dependsOn: 'alarm_quiet_enabled' },
        ],
      },
      {
        title: 'Test orders',
        note: 'Orders from test customers or the phone numbers below are test orders: left out of revenue, reports, the morning summary, rewards and rider pay. Customers still get their normal messages. You can also tick “Test order” on any order, or switch on “Test customer” on a customer.',
        explain: [
          ['Silent', 'Ops phones show the test order but never ring (recommended).'],
          ['Off', 'No alert at all for test orders. They still show in the job lists.'],
          ['Ring', 'Test orders ring like real ones (use this to test the alarm itself).'],
        ],
        fields: [
          { key: 'test_order_alarm_mode', label: 'Alarm for test orders', type: 'select', options: [['silent', 'Silent: show, don’t ring (recommended)'], ['off', 'Off: no alert at all'], ['ring', 'Ring like a real order']], hint: 'Pick Silent, Off or Ring. See what each one means above.', def: 'silent' },
          { key: 'test_phone_numbers', label: 'Test phone numbers', type: 'textarea', rows: 3, wide: true, hint: 'Orders from these numbers are always test orders. Separate with commas; only the last 10 digits count.', def: '', shows: ['Ops app', 'Admin'] },
        ],
      },
    ],
  },
  {
    id: 'ops-versions', area: 'Shop & ops app',
    title: 'Ops app updates',
    blurb: 'Make riders and shop staff update to a newer ops app, or just remind them.',
    shows: ['Ops app'],
    groups: [
      {
        fields: [
          { key: 'ops_min_supported_build', label: 'Block ops app builds older than', unit: 'build', hint: 'Older ops apps show “Update required” and can’t be used until updated. 0 = off. Ops builds are numbered separately from the customer app.', def: '0' },
          { key: 'ops_recommended_build', label: 'Suggest update below', unit: 'build', hint: '0 = off.', def: '0' },
          { key: 'ops_android_package_name', label: 'Android package', type: 'text', hint: 'Used by the Update button. Only change if the app’s store listing changes.', def: 'in.pezvo.pezvo_operations' },
          { key: 'ops_ios_app_store_id', label: 'iOS App Store ID', type: 'text', hint: 'If distributed on iOS.', def: '' },
          { key: 'ops_apk_url', label: 'Ops app download link', type: 'text', wide: true, hint: 'Shown on the Update required screen. Blank = Play Store.', def: '' },
        ],
      },
    ],
  },

  // ── Customer app ─────────────────────────────────────────────────────────
  {
    id: 'home', area: 'Customer app',
    title: 'Home screen cards',
    blurb: 'Which cards customers see on the app’s Home screen.',
    shows: ['Customer app'],
    groups: [
      {
        fields: [
          { key: 'home_active_order_with_banner', label: 'Active-order card when a banner is live', type: 'select', options: [['hide', 'Hide it (banner replaces it)'], ['below', 'Show it below the banner'], ['above', 'Keep it above the banner']], hint: 'The card that shows a customer’s current order.', def: 'hide' },
          { key: 'savings_jar_enabled', label: 'Savings jar', type: ON_OFF, hint: 'Shows how much the customer has saved.', def: 'true' },
          { key: 'care_promise_enabled', label: 'Care promise card', type: ON_OFF, hint: 'A short promise about how we look after clothes.', def: 'true' },
          { key: 'care_promise_title', label: 'Care promise title', type: 'text', wide: true, maxlength: 80, hint: '', def: 'Pezvo care promise', dependsOn: 'care_promise_enabled' },
          { key: 'care_promise_text', label: 'Care promise text', type: 'textarea', maxlength: 400, hint: '', def: 'Every item checked, cleaned with care and returned on time. Not happy? Free re-clean.', dependsOn: 'care_promise_enabled' },
        ],
      },
    ],
  },
  {
    id: 'ribbon', area: 'Customer app',
    title: 'Rewards ribbon',
    blurb: 'The gold bar at the bottom of the Home screen, just above the tab bar.',
    shows: ['Customer app'],
    groups: [
      {
        fields: [
          { key: 'home_rewards_ribbon_enabled', label: 'Show the rewards ribbon', type: ON_OFF, hint: 'Shows a waiting scratch card, today’s spin, or the text below.', def: 'true' },
          { key: 'home_ribbon_scratch_text', label: 'When a scratch card is waiting', type: 'text', wide: true, hint: '{n} becomes how many cards.', def: 'You have {n} scratch card(s) waiting', dependsOn: 'home_rewards_ribbon_enabled' },
          { key: 'home_ribbon_spin_text', label: 'When today’s spin is ready', type: 'text', wide: true, hint: 'Don’t type prizes here; the wheel shows them.', def: 'Your daily spin is ready', dependsOn: 'home_rewards_ribbon_enabled' },
          { key: 'home_ribbon_text', label: 'Otherwise', type: 'text', wide: true, hint: '{free_order} becomes e.g. “6th” from Customer app → Free order card. Blank hides the ribbon when there’s no spin or card.', def: 'Games, Pezvo Cash and your free {free_order} order', dependsOn: 'home_rewards_ribbon_enabled' },
        ],
      },
    ],
  },
  {
    id: 'festive', area: 'Customer app',
    title: 'Festive banner',
    blurb: 'A seasonal banner in the customer app, with an optional coupon code.',
    shows: ['Customer app'],
    groups: [
      {
        fields: [
          { key: 'festive_banner_enabled', label: 'Show the festive banner', type: ON_OFF, hint: 'Hidden outside the dates below, if set.', def: 'false' },
          { key: 'festive_banner_title', label: 'Title', type: 'text', wide: true, maxlength: 80, hint: '', def: 'Festive wardrobe care', dependsOn: 'festive_banner_enabled' },
          { key: 'festive_banner_subtitle', label: 'Subtitle', type: 'text', wide: true, maxlength: 160, hint: '', def: 'Silks, sherwanis and lehengas cleaned with extra care', dependsOn: 'festive_banner_enabled' },
          { key: 'festive_banner_code', label: 'Coupon code', type: 'text', maxlength: 40, hint: 'An existing coupon (Marketing & offers → Coupons). Optional.', def: '', dependsOn: 'festive_banner_enabled' },
          { key: 'festive_banner_starts', label: 'Starts', type: 'date', hint: 'Optional.', def: '', dependsOn: 'festive_banner_enabled' },
          { key: 'festive_banner_ends', label: 'Ends', type: 'date', hint: 'Optional.', def: '', dependsOn: 'festive_banner_enabled' },
        ],
      },
    ],
  },
  {
    id: 'loyalty', area: 'Customer app',
    title: 'Free order card',
    blurb: 'The stamp card in the app: every Nth delivered order earns a free order.',
    shows: ['Customer app'],
    groups: [
      {
        fields: [
          { key: 'loyalty_free_order_enabled', label: 'Run the stamp card', type: ON_OFF, hint: 'Off stops new free orders. Ones already given stay valid.', def: 'true' },
          { key: 'loyalty_orders_needed', label: 'Orders needed', unit: 'orders', hint: '5 = the 6th order is free.', def: '5', dependsOn: 'loyalty_free_order_enabled' },
          { key: 'loyalty_min_order_amount', label: 'Order must be at least', unit: '₹', hint: 'Smaller orders don’t earn a stamp.', def: '300', dependsOn: 'loyalty_free_order_enabled' },
          { key: 'loyalty_window_days', label: 'Stamps last', unit: 'days', hint: 'Stamps older than this no longer count.', def: '60', dependsOn: 'loyalty_free_order_enabled' },
          { key: 'loyalty_reward_cap', label: 'Free order worth up to', unit: '₹', hint: 'Given as a personal coupon.', def: '300', dependsOn: 'loyalty_free_order_enabled' },
          { key: 'loyalty_reward_valid_days', label: 'Free order valid for', unit: 'days', hint: 'How long the customer has to use it.', def: '30', dependsOn: 'loyalty_free_order_enabled' },
        ],
      },
    ],
  },
  {
    id: 'map', area: 'Customer app',
    title: 'Address map',
    blurb: 'The map customers use to pin their address when booking.',
    shows: ['Customer app'],
    groups: [
      {
        note: 'Blank = free OpenStreetMap tiles (fine while traffic is small). For more traffic, paste a tile address from a map provider such as MapTiler. Changes reach the app without a new release.',
        fields: [
          { key: 'map_tile_url', label: 'Map tile address', type: 'text', wide: true, hint: 'Must start with https:// and contain {z}, {x} and {y}. Example: https://api.maptiler.com/maps/streets-v2/256/{z}/{x}/{y}.png?key=YOUR_KEY', def: '' },
          { key: 'map_tile_attribution', label: 'Map credit line', type: 'text', wide: true, hint: 'Shown on the map, as the provider asks. Blank = © OpenStreetMap contributors.', def: '' },
        ],
      },
    ],
  },
  {
    id: 'versions', area: 'Customer app',
    title: 'Customer app updates',
    blurb: 'Make customers update to a newer app, or just remind them.',
    shows: ['Customer app'],
    groups: [
      {
        fields: [
          { key: 'min_supported_build', label: 'Block builds older than', unit: 'build', hint: 'Forced update. 0 = off.', def: '0' },
          { key: 'recommended_build', label: 'Suggest update below', unit: 'build', hint: 'Dismissible prompt. 0 = off.', def: '0' },
          { key: 'android_package_name', label: 'Android package', type: 'text', hint: 'Used by the Update button. Only change if the app’s store listing changes.', def: 'com.pezvo.pezvo_app' },
          { key: 'ios_app_store_id', label: 'iOS App Store ID', type: 'text', hint: 'Set after App Store launch.', def: '' },
        ],
      },
    ],
  },
  {
    id: 'care-levels', area: 'Customer app',
    title: 'Ironing levels & booking pop-up',
    blurb: 'The ironing levels (and their prices) customers pick from in the pop-up while booking.',
    shows: ['Customer app'],
    groups: [],
    link: 'care-levels',
  },

  {
    id: 'brand-logo', area: 'Customer app',
    title: 'Brand logo',
    blurb: 'The Pezvo logo inside the customer app, ops app and invoices. The website and this portal show the same logo (built-in copy, updated on request).',
    shows: ['Customer app', 'Ops app', 'Bills & invoices'],
    groups: [],
    link: 'brand-logo',
  },

  // ── Orders & delivery ────────────────────────────────────────────────────
  {
    id: 'turnaround', area: 'Orders & delivery',
    title: 'Delivery times',
    blurb: 'How long orders take to come back. Customers see these numbers in the app and on the website.',
    shows: ['Customer app', 'Website'],
    groups: [
      {
        fields: [
          { key: 'delivery_hours_standard', label: 'Standard orders back in', unit: 'hours', hint: 'Shown on Home, service pages and at checkout.', def: '48' },
          { key: 'delivery_hours_specialty', label: 'Shoes, bags and specialty items back in', unit: 'hours', hint: '', def: '72' },
          { key: 'delivery_hours_express', label: 'Express orders back in', unit: 'hours', hint: 'The express price is set in Orders & delivery → Minimum order & charges.', def: '24' },
        ],
      },
    ],
  },
  {
    id: 'urgent', area: 'Orders & delivery',
    title: 'Urgent pickup',
    blurb: 'The “As soon as possible” pickup choice customers see when booking.',
    shows: ['Customer app'],
    groups: [
      {
        fields: [
          { key: 'urgent_pickup_enabled', label: 'Offer urgent pickup', type: ON_OFF, hint: 'Shows "As soon as possible" at booking during the hours below.', def: 'true' },
          { key: 'urgent_pickup_fee', label: 'Urgent pickup fee', unit: '₹', hint: 'Added to the order. 0 = free.', def: '0', dependsOn: 'urgent_pickup_enabled', shows: ['Customer app', 'Bills & invoices'] },
          { key: 'urgent_hours_open', label: 'Available from', unit: 'hour (0–23)', hint: 'e.g. 8 = 8 AM.', def: '8', dependsOn: 'urgent_pickup_enabled' },
          { key: 'urgent_hours_close', label: 'Available until', unit: 'hour (0–23)', hint: 'e.g. 21 = 9 PM.', def: '21', dependsOn: 'urgent_pickup_enabled' },
        ],
      },
    ],
  },
  {
    id: 'charges', area: 'Orders & delivery',
    title: 'Minimum order & charges',
    blurb: 'The smallest order you accept, the express charge, and the student discount on every bill.',
    shows: ['Customer app', 'Bills & invoices'],
    groups: [
      {
        fields: [
          { key: 'min_order_value', label: 'Minimum order value', unit: '₹', hint: 'Smaller orders are charged this amount. 0 = no minimum.', def: '0' },
          { key: 'express_charge_percent', label: 'Express delivery charge', unit: '% of bill', hint: '0 = express is free.', def: '0' },
          { key: 'student_discount_percent', label: 'Student discount', unit: '%', hint: 'For verified students. Counts as the order’s one offer.', def: '20' },
        ],
      },
    ],
  },

  // ── Money & bills ────────────────────────────────────────────────────────
  {
    id: 'gst', area: 'Money & bills',
    title: 'GST',
    blurb: 'Whether bills include GST, and at what rate.',
    shows: ['Bills & invoices', 'Customer app'],
    groups: [
      {
        fields: [
          { key: 'tax_enabled', label: 'Charge GST', type: ON_OFF, hint: 'Off = plain bill with no tax.', def: 'false' },
          { key: 'tax_percent', label: 'GST rate', unit: '%', hint: 'Split as CGST + SGST. Confirm with your CA.', def: '0', dependsOn: 'tax_enabled' },
        ],
      },
    ],
  },
  {
    id: 'invoice', area: 'Money & bills',
    title: 'Invoice & UPI',
    blurb: 'What prints on invoices, and where customers’ UPI payments go.',
    shows: ['Bills & invoices', 'Customer app'],
    groups: [
      {
        fields: [
          { key: 'invoice_business_name', label: 'Legal business name', type: 'text', wide: true, hint: 'Shown on invoices.', def: 'Bit2sky India Pvt Ltd', shows: ['Bills & invoices'] },
          { key: 'gstin', label: 'GSTIN', type: 'text', hint: 'Blank if not registered.', def: '', shows: ['Bills & invoices'] },
          { key: 'invoice_prefix', label: 'Invoice number prefix', type: 'text', hint: 'e.g. PEZVO → PEZVO/25-26/0042.', def: 'PEZVO', shows: ['Bills & invoices'] },
          { key: 'upi_vpa', label: 'UPI ID', type: 'text', hint: 'e.g. pezvo@okhdfcbank. Blank hides the UPI button.', def: '', shows: ['Customer app'] },
          { key: 'upi_payee_name', label: 'UPI payee name', type: 'text', hint: 'Shown in the customer’s UPI app.', def: 'Pezvo', shows: ['Customer app'] },
        ],
      },
    ],
  },
  {
    id: 'wallet', area: 'Money & bills',
    title: 'Gift cards',
    blurb: 'Gift card codes customers can redeem into Pezvo Cash. Pezvo Cash limits are under Rewards (₹).',
    shows: ['Customer app'],
    groups: [
      {
        fields: [
          { key: 'gift_cards_enabled', label: 'Gift cards', type: ON_OFF, hint: 'Customers can redeem gift card codes (Marketing & offers → Gift cards) into their Pezvo Cash.', def: 'false', shows: ['Customer app'] },
        ],
      },
    ],
  },

  // ── Rewards ──────────────────────────────────────────────────────────────
  {
    id: 'rewards', area: 'Rewards',
    title: 'Rewards (₹)',
    blurb: 'Every reward is Pezvo Cash in rupees: cashback, welcome money, refer & earn, golden hour, daily check-in, games and scratch cards, and how much of a bill Pezvo Cash can pay.',
    shows: ['Customer app', 'Bills & invoices'],
    groups: [
      {
        title: 'Pezvo Cash on a bill',
        note: 'Pezvo Cash is used on the final bill. For rider-counts orders that is at pickup.',
        fields: [
          { key: 'wallet_max_rupees_per_order', label: 'Pezvo Cash per order, at most', unit: '₹ per order', hint: 'e.g. 75: a ₹600 bill takes ₹75 from Pezvo Cash. 0 = no ₹ limit.', def: '75' },
          { key: 'wallet_max_percent_per_order', label: 'Pezvo Cash per order, at most', unit: '% of items', hint: 'Optional extra limit. 0 = no % limit (flat ₹ limit only).', def: '0' },
          { key: 'wallet_coupon_exclusive', label: 'Coupon or Pezvo Cash, not both', type: ON_OFF, hint: 'On: one order uses either a coupon/promo code or Pezvo Cash. Off: coupon first, then Pezvo Cash.', def: 'true' },
        ],
      },
      {
        title: 'Cashback',
        fields: [
          { key: 'cashback_percent', label: 'Cashback on every order', unit: '% of amount paid', hint: 'Added to Pezvo Cash when the order is delivered, rounded down to whole rupees (₹349 at 1% = ₹3). Test orders get none. 0 = off.', def: '1' },
        ],
      },
      {
        title: 'Welcome money',
        fields: [
          { key: 'welcome_wallet_amount', label: 'Welcome money for new customers', unit: '₹', hint: 'Added to Pezvo Cash at sign-up and shown in the welcome popup. 0 = stop.', def: '300' },
          { key: 'welcome_wallet_expiry_days', label: 'Welcome money expires after', unit: 'days', hint: '0 = never.', def: '90' },
        ],
      },
      {
        title: 'Refer & earn',
        explain: [
          ['Who gets it', 'The person who shared the code. The friend already gets the welcome money.'],
          ['On hold', 'The reward shows as on hold from the moment the friend signs up with the code.'],
          ['Released', 'When the friend has an order of at least the minimum (after discounts, before Pezvo Cash). Smaller orders don’t count; a later bigger one does. Cancelled and test orders never count.'],
        ],
        fields: [
          { key: 'referral_reward_rupees', label: 'Reward for the person who shares', unit: '₹', hint: 'Fixed when the friend joins, so changing it doesn’t change rewards already on hold. 0 = no reward.', def: '100', shows: ['Customer app', 'Website'] },
          { key: 'referral_friend_reward_rupees', label: 'Extra reward for the friend', unit: '₹', hint: 'Usually 0 (they get the welcome money).', def: '0', shows: ['Customer app'] },
          { key: 'referral_min_order_rupees', label: 'Friend’s order must be at least', unit: '₹', hint: 'Bill after coupons and discounts, before Pezvo Cash.', def: '299', shows: ['Customer app', 'Website'] },
          { key: 'referral_credit_on', label: 'Release the reward when the order is', type: 'select', options: [['delivered', 'Delivered (safer)'], ['placed', 'Placed']], hint: 'Delivered: the referrer is told the order was placed and gets the money after delivery.', def: 'delivered' },
          { key: 'referral_requires_review', label: 'Check referrals before paying', type: ON_OFF, hint: 'On: the reward waits in Customers → Referrals to check until you look at the friend’s mobile number and approve. Off: paid straight away.', def: 'true' },
          { key: 'referral_reminder_days', label: 'Remind the referrer after', unit: 'days', hint: 'If the friend hasn’t ordered by then, the referrer gets one reminder. 0 = off.', def: '7' },
          { key: 'refer_title', label: 'Refer & earn title', type: 'text', wide: true, hint: 'Shown on the Refer & earn card in the app.', def: 'Refer & Earn ₹100', shows: ['Customer app'] },
          { key: 'refer_subtitle', label: 'Refer & earn line', type: 'text', wide: true, hint: 'Say the amount, the minimum order and when it’s paid.', def: 'Get ₹100 Pezvo Cash when your friend’s first order of ₹299+ is delivered', shows: ['Customer app'] },
          { key: 'refer_share_text', label: 'Share message', type: 'textarea', rows: 5, maxlength: 600, hint: '{code} becomes the customer’s code.', def: 'Hey! I use Pezvo for laundry. Sign up with my code and get welcome money for your first order.\n\nCode: {code}', shows: ['Customer app'] },
        ],
      },
      {
        title: 'Golden hour',
        fields: [
          { key: 'golden_hour_enabled', label: 'Golden hour', type: ON_OFF, hint: 'One pickup slot a day earns bonus Pezvo Cash on delivery.', def: 'true', shows: ['Customer app'] },
          { key: 'golden_hour_rupees', label: 'Golden hour bonus', unit: '₹', hint: 'Whole rupees. 0 = no bonus.', def: '10', dependsOn: 'golden_hour_enabled', shows: ['Customer app'] },
        ],
      },
      {
        title: 'Daily check-in',
        fields: [
          { key: 'streak_rewards_rupees', label: 'Pezvo Cash per check-in day', type: 'text', wide: true, hint: 'Whole rupees for day 1, 2, 3…, typed like [1,1,2,2,3,5,10]. After the last day it repeats the last amount. Missing a day starts again at day 1.', def: '[1,1,2,2,3,5,10]', shows: ['Customer app'] },
        ],
      },
      {
        title: 'Games',
        fields: [
          { key: 'games_enabled', label: 'Games', type: ON_OFF, hint: 'Bubble Pop and Sock Match. Off hides the prize and stops new plays.', def: 'true', shows: ['Customer app'] },
          { key: 'game_max_rupees_per_play', label: 'Most one play can win', unit: '₹', hint: 'A perfect game wins this; lower scores win less (rounded down).', def: '2', dependsOn: 'games_enabled', shows: ['Customer app'] },
          { key: 'game_max_rupees_per_day', label: 'Most games can win in a day', unit: '₹ per customer', hint: 'Across all games.', def: '5', dependsOn: 'games_enabled', shows: ['Customer app'] },
          { key: 'game_max_plays_per_day', label: 'Plays per game per day', unit: 'plays', hint: '', def: '3', dependsOn: 'games_enabled', shows: ['Customer app'] },
        ],
      },
      {
        title: 'Scratch cards',
        fields: [
          { key: 'scratch_prizes', label: 'Prizes on the delivery scratch card', type: 'textarea', rows: 7, maxlength: 2000, hint: 'One card per delivered order. Each prize: type WalletCredit (₹ to Pezvo Cash), FlatDiscount (₹ off coupon), PercentDiscount (% off coupon), FreeDelivery or BetterLuck, a value and a weight (higher = more often). No coin prizes.', def: '[{"type":"WalletCredit","value":10,"weight":30},{"type":"WalletCredit","value":20,"weight":20},{"type":"WalletCredit","value":50,"weight":8},{"type":"WalletCredit","value":5,"weight":20},{"type":"PercentDiscount","value":10,"weight":12},{"type":"BetterLuck","value":0,"weight":10}]', shows: ['Customer app'] },
        ],
      },
      {
        title: 'Old coins → Pezvo Cash',
        note: 'Coins are retired. Use “Convert all coins to Pezvo Cash” below once; customers keep using old app versions safely.',
        fields: [
          { key: 'coin_conversion_rate', label: 'Coins per ₹1', unit: 'coins', hint: '10 = 105 coins become ₹10 (rounded down per customer).', def: '10' },
          { key: 'coin_conversion_message', label: 'Message after converting', type: 'text', wide: true, maxlength: 300, hint: '{coins} and {rupees} are filled in.', def: 'Your {coins} coins are now ₹{rupees} in Pezvo Cash. Use it on your next order.' },
        ],
      },
    ],
  },

  // ── Marketing attribution ────────────────────────────────────────────────
  {
    id: 'attribution', area: 'Customer app',
    title: 'Where customers came from',
    blurb: 'The one-tap “How did you hear about Pezvo?” question and App Store campaign tracking. Results: Marketing → Sources.',
    shows: ['Customer app'],
    groups: [
      {
        fields: [
          { key: 'heard_from_options', label: '“How did you hear” answers', type: 'textarea', maxlength: 900, rows: 9, hint: 'One answer per line (up to 15). “Pezvo salesperson” then shows the list of active salespeople from Marketing → Channels; “Other” asks for a short text.', def: 'Instagram / Facebook\nYouTube\nGoogle search\nFriend or family\nPezvo salesperson\nPoster or leaflet\nIn my society / building\nWhatsApp\nOther' },
          { key: 'apple_provider_token', label: 'Apple provider token', type: 'text', hint: 'App Store Connect → Analytics campaign provider token (pt). Leave blank if unknown.', def: '' },
        ],
      },
    ],
  },

  // ── Website ──────────────────────────────────────────────────────────────
  {
    id: 'festival', area: 'Website',
    title: 'Festival mode',
    blurb: 'A festival look and an offer ribbon on the website.',
    shows: ['Website'],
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
    blurb: 'The headline, images and care tips on the website’s festival page.',
    shows: ['Website'],
    groups: [
      {
        fields: [
          { key: 'festival_headline', label: 'Headline', type: 'text', wide: true, hint: 'Five words or fewer.', def: '' },
          { key: 'festival_subline', label: 'Support line', type: 'text', wide: true, hint: 'Only promise what checkout enforces.', def: '' },
          { key: 'festival_hero_image_url', label: 'Desktop image link', type: 'text', wide: true, hint: '1920×900, no text. Upload in Banners, paste the link. Blank = website banner.', def: '' },
          { key: 'festival_hero_image_mobile_url', label: 'Mobile image link', type: 'text', wide: true, hint: '1080×1080. Blank = desktop image.', def: '' },
          { key: 'festival_hero_video_url', label: 'Video link', type: 'text', wide: true, hint: 'Optional silent MP4, 6–10 s, under 8 MB.', def: '' },
          { key: 'festival_tips', label: 'Care tips (list)', type: 'textarea', hint: 'Up to 6, typed like ["Air zari sarees before storing", "Fold silk inside out"].', def: '' },
        ],
      },
    ],
  },
  {
    id: 'support-contact', area: 'Website',
    title: 'Support contact',
    blurb: 'The phone and email customers see on Help & Support in the app and on the website contact page.',
    shows: ['Customer app', 'Website'],
    groups: [
      {
        fields: [
          { key: 'contact_email', label: 'Support email', type: 'text', wide: true, hint: 'A mailbox someone reads, e.g. pezvo.official@gmail.com.', def: '' },
          { key: 'contact_phone', label: 'Support phone', type: 'text', hint: 'With country code, e.g. +918828676480 (also used for WhatsApp).', def: '' },
        ],
      },
    ],
  },
  {
    id: 'enquiry-emails', area: 'Website',
    title: 'New enquiry emails',
    blurb: 'Who gets an email when someone asks for a callback on the website.',
    shows: ['Website', 'Admin'],
    groups: [
      {
        fields: [
          { key: 'lead_alert_emails', label: 'Email new enquiries to', type: 'text', wide: true, hint: 'One or more emails, separated by commas. Blank = no emails.', def: '' },
        ],
      },
    ],
  },
  {
    id: 'daily-summary', area: 'Website',
    title: 'Morning summary email',
    blurb: 'Every day at 8:00 AM: late orders, pickups with no rider, Ready orders with no delivery time and more. Same list as “Needs attention today” on the dashboard.',
    shows: ['Admin'],
    groups: [
      {
        fields: [
          { key: 'daily_summary_email', label: 'Send the morning summary to', type: 'text', wide: true, hint: 'One or more emails, separated by commas. Blank = off. Never saved = goes to the business inbox.', def: '' },
        ],
      },
    ],
  },

  // ── Connections ──────────────────────────────────────────────────────────
  {
    id: 'integrations', area: 'Connections',
    title: 'Integrations',
    blurb: 'Keys for outside services the apps use, such as the AI booking assistant.',
    shows: ['Customer app'],
    groups: [],
  },
];

/** Rail groups, in order, each with a short "what this area is" line. */
const AREAS: { name: string; about: string }[] = [
  { name: 'Shop & ops app', about: 'How the shop and riders work in the ops app' },
  { name: 'Customer app', about: 'What customers see in the Pezvo app' },
  { name: 'Orders & delivery', about: 'Delivery times, urgent pickup, minimum order' },
  { name: 'Money & bills', about: 'Tax, invoices, UPI and gift cards' },
  { name: 'Rewards', about: 'Pezvo Cash: cashback, refer & earn, games' },
  { name: 'Website', about: 'The pezvo website and enquiries' },
  { name: 'Connections', about: 'Outside services and keys' },
];

/** Old tab links (#shop, ?tab=orders…) still land on the right tab. */
const OLD_IDS: Record<string, string> = {
  orders: 'charges', operations: 'barcode', billing: 'invoice',
  shop: 'barcode', barcode: 'barcode', tags: 'barcode', garment: 'barcode',
  riders: 'reminders', reminder: 'reminders', quiet: 'alarms', 'test-orders': 'alarms',
  tax: 'gst', referral: 'rewards', coins: 'rewards', 'pezvo-cash': 'rewards',
  enquiries: 'enquiry-emails', leads: 'enquiry-emails',
};

/** Chip colour per place. */
const WHERE_CLASS: Record<Where, string> = {
  'Customer app': 'w-cust', 'Ops app': 'w-ops', 'Website': 'w-web', 'Bills & invoices': 'w-bill', 'Admin': 'w-admin',
};

@Component({
  selector: 'app-settings-page',
  standalone: true,
  imports: [CommonModule, FormsModule, RouterLink, BrandLogoCardComponent, CoinConversionCardComponent],
  template: `
    <div class="page">
      <header class="top">
        <div>
          <h1>Settings</h1>
          <p class="sub">Grouped by where each setting shows: the shop, the customer app, bills or the website. Changes apply as soon as you save.</p>
        </div>
        <input class="search" type="search" placeholder="Find a setting…" aria-label="Find a setting"
          [ngModel]="query()" (ngModelChange)="query.set($event)" />
      </header>

      <p *ngIf="loading">Loading…</p>

      <div class="layout" *ngIf="!loading">
        <nav class="rail" aria-label="Settings sections">
          <div class="area" *ngFor="let a of areasShown()">
            <div class="area-h">{{ a.name }}<span class="area-about">{{ a.about }}</span></div>
            <button *ngFor="let s of sectionsIn(a.name)" type="button" class="tab"
              [class.active]="!query() && active() === s.id" [attr.aria-current]="!query() && active() === s.id ? 'page' : null"
              (click)="open(s.id)">
              <span class="t">{{ s.title }}<span class="ext" *ngIf="s.link === 'care-levels'" aria-hidden="true"> →</span></span>
              <span class="dot" *ngIf="sectionDirty(s)" title="Unsaved changes" aria-label="unsaved changes"></span>
            </button>
          </div>
        </nav>

        <main class="panel">
          <ng-container *ngFor="let s of visibleSections(); trackBy: trackSection">
            <section class="sec">
              <p class="crumb" *ngIf="query()">{{ s.area }} › {{ s.title }}</p>
              <h2>{{ s.title }}</h2>
              <p class="blurb"><b>What this controls:</b> {{ s.blurb }}</p>
              <p class="where">
                <span class="where-l">Shows in:</span>
                <span *ngFor="let w of s.shows" class="chip" [ngClass]="whereClass(w)">{{ w }}</span>
              </p>

              <app-brand-logo-card *ngIf="s.link === 'brand-logo'"></app-brand-logo-card>

              <div class="linkcard" *ngIf="s.link === 'care-levels'">
                <div>
                  <b>Ironing levels are set on the Care levels page</b>
                  <span>Names, prices and pictures of each ironing level, and the pop-up customers see when they choose one while booking, are all edited on the service’s Care levels page.</span>
                </div>
                <button type="button" class="btn primary" (click)="openCareLevels()" [disabled]="openingCare">{{ openingCare ? 'Opening…' : 'Open Care levels →' }}</button>
              </div>

              <div class="callout" *ngIf="s.id === 'ribbon' && showRibbonCallout()">
                <div>
                  <b>Looking for the offer ribbon at the top of the app?</b>
                  <span>Offer ribbons (the gold bar and scrolling ticker on Home, Services and Summary) have their own page. Two or more live ribbons scroll as one ticker.</span>
                </div>
                <a routerLink="/offer-ribbons" class="btn ghost">Open Offer ribbons →</a>
              </div>

              <div class="group" *ngFor="let g of groupsFor(s)">
                <h3 *ngIf="g.title">{{ g.title }}</h3>
                <ul class="explain" *ngIf="g.explain">
                  <li *ngFor="let e of g.explain"><b>{{ e[0] }}</b><span>{{ e[1] }}</span></li>
                </ul>
                <p class="note" *ngIf="g.note">{{ g.note }}</p>

                <div class="row" *ngFor="let f of g.fields; trackBy: trackKey" [class.off]="isOff(f)" [class.changed]="isChanged(f)">
                  <ng-container [ngSwitch]="f.type || 'number'">
                    <ng-container *ngSwitchCase="'bool'">
                      <div class="txt">
                        <label class="lbl" [attr.for]="f.key">{{ f.label }}</label>
                        <span class="hint" *ngIf="f.hint">{{ f.hint }}</span>
                        <span class="fwhere"><span class="where-l">Shows in:</span>
                          <span *ngFor="let w of whereFor(f, s)" class="chip sm" [ngClass]="whereClass(w)">{{ w }}</span></span>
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
                        <span class="fwhere"><span class="where-l">Shows in:</span>
                          <span *ngFor="let w of whereFor(f, s)" class="chip sm" [ngClass]="whereClass(w)">{{ w }}</span></span>
                      </div>
                      <div class="ctl" [class.wide]="f.wide || f.type === 'textarea'">
                        <select *ngIf="f.type === 'select'" [id]="f.key" [(ngModel)]="model[f.key]" [disabled]="isOff(f)">
                          <option *ngFor="let o of f.options" [value]="o[0]">{{ o[1] }}</option>
                        </select>
                        <textarea *ngIf="f.type === 'textarea'" [id]="f.key" [rows]="f.rows || 3" [attr.maxlength]="f.maxlength || null"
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

              <app-coin-conversion-card *ngIf="s.id === 'rewards' && !query()"></app-coin-conversion-card>

              <div class="group" *ngIf="s.id === 'integrations' && secretMatches()">
                <div class="row" *ngFor="let f of secretFields">
                  <div class="txt">
                    <label class="lbl" [attr.for]="f.key">{{ f.label }}</label>
                    <span class="hint">{{ f.hint }}</span>
                    <span class="fwhere"><span class="where-l">Shows in:</span>
                      <span *ngFor="let w of s.shows" class="chip sm" [ngClass]="whereClass(w)">{{ w }}</span></span>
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
      .layout { display: grid; grid-template-columns: 240px 1fr; gap: 20px; align-items: start; }
      .rail { position: sticky; top: 16px; display: flex; flex-direction: column; gap: 4px; background: #fff; border: 1px solid var(--line); border-radius: 14px; padding: 8px; }
      .area + .area { margin-top: 6px; padding-top: 6px; border-top: 1px solid var(--line); }
      .area-h { font-size: 11px; font-weight: 700; text-transform: uppercase; letter-spacing: .06em; color: var(--muted); padding: 6px 12px 4px; display: flex; flex-direction: column; gap: 1px; }
      .area-about { font-size: 11.5px; font-weight: 400; text-transform: none; letter-spacing: 0; color: var(--muted); opacity: .85; line-height: 1.3; }
      .ext { color: var(--muted); font-weight: 400; }
      .tab.active .ext { color: inherit; }
      .crumb { margin: 0 0 4px; font-size: 12px; font-weight: 700; text-transform: uppercase; letter-spacing: .05em; color: var(--teal); }
      .where { display: flex; flex-wrap: wrap; align-items: center; gap: 6px; margin: 0 0 8px; }
      .where-l { font-size: 12px; color: var(--muted); font-weight: 600; }
      .fwhere { display: flex; flex-wrap: wrap; align-items: center; gap: 4px; margin-top: 3px; }
      .fwhere .where-l { font-size: 11px; font-weight: 500; }
      .chip { display: inline-flex; align-items: center; height: 22px; padding: 0 9px; border-radius: 999px; font-size: 12px; font-weight: 600; border: 1px solid transparent; }
      .chip.sm { height: 18px; padding: 0 7px; font-size: 11px; }
      .w-cust { background: #e3f4f6; color: #04505f; border-color: #b6dfe5; }
      .w-ops { background: #fff3e0; color: #8a4b00; border-color: #f5d6a8; }
      .w-web { background: #ede9fe; color: #5b21b6; border-color: #d6ccfb; }
      .w-bill { background: #e6f4ec; color: #1f6f43; border-color: #bfe0cc; }
      .w-admin { background: #eef1f4; color: #3c4a55; border-color: #d5dbe1; }
      .explain { list-style: none; margin: 10px 0 6px; padding: 0; display: grid; gap: 8px; }
      .explain li { display: grid; grid-template-columns: 90px 1fr; gap: 10px; align-items: baseline; padding: 10px 12px; border: 1px solid var(--line); border-radius: 10px; background: var(--soft); font-size: 13.5px; line-height: 1.45; }
      .explain b { color: var(--teal); }
      .linkcard { display: flex; align-items: center; justify-content: space-between; gap: 14px; flex-wrap: wrap; background: var(--soft); border: 1px solid var(--line); border-radius: 12px; padding: 14px 16px; margin: 10px 0 4px; }
      .linkcard div { display: flex; flex-direction: column; gap: 3px; font-size: 13.5px; color: var(--muted); max-width: 560px; }
      .linkcard b { font-size: 14.5px; color: var(--ink); }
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
  sectionsIn(a: string) { return SECTIONS.filter(s => s.area === a && this.allowed(s)); }
  /** Areas with at least one tab this person may open. */
  areasShown() { return AREAS.filter(a => this.sectionsIn(a.name).length > 0); }
  /** Full settings access; without it only the Alarms & test orders tab (alarms.settings). */
  get full() { return this.perms.has('settings.manage'); }
  allowed(s: Section) { return this.full || s.id === ALARMS_SECTION; }
  /** Which tab each setting lives on (for search and "shows in"). */
  private readonly sectionOf = new Map(SECTIONS.flatMap(s => s.groups.flatMap(g => g.fields.map(f => [f.key, s] as const))));
  openingCare = false;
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
    if (!q) return this.sections.filter(s => s.id === this.active() && this.allowed(s));
    return this.sections.filter(s => this.allowed(s)).filter(s =>
      s.groups.some(g => g.fields.some(f => this.matches(f, q))) ||
      (!!s.link && this.sectionMatches(s, q)) ||
      (s.id === 'integrations' && this.secretMatches()));
  });

  readonly dirtyCount = computed(() => {
    this.rev();
    return this.allFields.filter(f => this.isChanged(f)).length +
      this.secretFields.filter(f => (this.secretModel[f.key] || '').trim()).length;
  });

  constructor(private svc: SettingsService, private catalog: CatalogService, private router: Router,
              private perms: PermissionsService) {
    if (!this.full) this.active.set(ALARMS_SECTION);
  }

  whereFor(f: Field, s: Section): Where[] { return f.shows ?? s.shows; }
  whereClass(w: Where): string { return WHERE_CLASS[w]; }

  /** Open the Care levels page of the service that uses ironing levels. */
  openCareLevels(): void {
    this.openingCare = true;
    this.catalog.listServices().subscribe({
      next: (list) => {
        this.openingCare = false;
        const svc = list.find(x => x.careLevelsEnabled);
        if (svc) this.router.navigate(['/catalog/services', svc.id, 'care-levels']);
        else this.router.navigate(['/catalog']);
      },
      error: () => { this.openingCare = false; this.router.navigate(['/catalog']); },
    });
  }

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
    if (!h && typeof location !== 'undefined') {
      try { h = new URLSearchParams(location.search).get('tab') || ''; } catch { h = ''; }
    }
    h = h.trim().toLowerCase();
    if (!SECTIONS.some(s => s.id === h)) h = OLD_IDS[h] ?? h;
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

  /** Search the setting's label, help, key, and its tab and group names. */
  private matches(f: Field, q: string) {
    const s = this.sectionOf.get(f.key);
    const ctx = s ? `${s.area} ${s.title} ${(f.shows ?? s.shows).join(' ')}` : '';
    return `${f.label} ${f.hint} ${f.key} ${ctx}`.toLowerCase().includes(q);
  }

  private sectionMatches(s: Section, q: string) {
    return `${s.area} ${s.title} ${s.blurb}`.toLowerCase().includes(q);
  }

  secretMatches() {
    const q = this.query().trim().toLowerCase();
    return !q || this.secretFields.some(f => this.matches(f, q)) || 'connections integrations api key'.includes(q);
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
    const whole: [string, string][] = [
      ['golden_hour_rupees', 'Golden hour bonus'], ['referral_reward_rupees', 'Referral reward'],
      ['referral_friend_reward_rupees', 'Friend’s referral reward'], ['game_max_rupees_per_play', 'Most one play can win'],
      ['game_max_rupees_per_day', 'Most games can win in a day'], ['game_max_plays_per_day', 'Plays per game per day'],
      ['referral_reminder_days', 'Reminder days'], ['coin_conversion_rate', 'Coins per ₹1'],
    ];
    for (const [key, label] of whole) {
      const n = Number(m[key]);
      if (!Number.isInteger(n) || n < 0 || n > 10000) return { msg: `${label} must be a whole number between 0 and 10000.`, key };
    }
    if (Number(m['coin_conversion_rate']) < 1) return { msg: 'Coins per ₹1 must be at least 1.', key: 'coin_conversion_rate' };
    const pct = Number(m['cashback_percent']);
    if (!(pct >= 0 && pct <= 100)) return { msg: 'Cashback must be between 0 and 100%.', key: 'cashback_percent' };
    try {
      const days = JSON.parse(m['streak_rewards_rupees'] || '');
      if (!Array.isArray(days) || days.length === 0 || days.length > 31 || days.some((d: unknown) => typeof d !== 'number' || d < 0 || d > 10000 || !Number.isInteger(d)))
        throw new Error();
    } catch {
      return { msg: 'Daily check-in must look like [1,1,2,2,3,5,10] (whole rupees, up to 31 days).', key: 'streak_rewards_rupees' };
    }
    try {
      const allowed = ['WalletCredit', 'FlatDiscount', 'PercentDiscount', 'FreeDelivery', 'BetterLuck'];
      const prizes = JSON.parse(m['scratch_prizes'] || '');
      if (!Array.isArray(prizes) || prizes.length === 0) throw new Error();
      for (const p of prizes) {
        if (!p || !allowed.includes(p.type) || typeof p.value !== 'number' || typeof p.weight !== 'number' || p.weight <= 0 || p.value < 0)
          throw new Error();
      }
    } catch {
      return { msg: 'Scratch card prizes: each needs a type (WalletCredit, FlatDiscount, PercentDiscount, FreeDelivery or BetterLuck), a value and a weight above 0.', key: 'scratch_prizes' };
    }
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
    // Without settings.manage only the alarm tab's keys are sent (the server
    // refuses anything else).
    const editable = this.full ? this.allFields
      : SECTIONS.filter(s => this.allowed(s)).flatMap(s => s.groups.flatMap(g => g.fields));
    for (const f of editable) {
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
        for (const f of editable) this.model[f.key] = updates[f.key];
        // Server tidies test phone numbers (last 10 digits).
        if (cfg['test_phone_numbers'] != null) this.model['test_phone_numbers'] = cfg['test_phone_numbers'];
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
