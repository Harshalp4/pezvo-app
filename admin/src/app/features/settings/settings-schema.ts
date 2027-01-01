/**
 * Every setting on the Settings pages: one AppConfig key per field, all stored
 * as strings. Sections are the cards; categories group the cards into the
 * pages under /settings/:category. Keys, defaults and validation are the same
 * as the old single Settings page; only the grouping changed.
 */

export type FieldType = 'number' | 'text' | 'bool' | 'select' | 'textarea' | 'date';

/** Where a setting takes effect, shown as a coloured chip. */
export type Where = 'Customer app' | 'Ops app' | 'Website' | 'Bills & invoices' | 'Admin';

export interface Field {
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
  /** Where this one setting shows, when it differs from its card. */
  shows?: Where[];
  /** Write-only secret (masked by the server, sent only when retyped). */
  secret?: boolean;
}

export interface Group {
  title?: string;
  note?: string;
  /** Bullet lines explaining choices, shown above the fields. */
  explain?: [string, string][];
  fields: Field[];
}

/** A card with something other than plain fields. */
export type Special = 'care-levels' | 'brand-logo' | 'coin-conversion' | 'secrets' | 'ribbon-callout';

export interface Section {
  id: string;
  title: string;
  /** One sentence: what this card controls. */
  blurb: string;
  /** Where these settings take effect. */
  shows: Where[];
  groups: Group[];
  special?: Special;
}

const ON_OFF = 'bool' as const;

/** Every card. Which page each sits on is set in CATEGORIES below. */
export const SECTIONS: Section[] = [
  {
    id: 'barcode',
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
    id: 'reminders',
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
    ],
  },
  {
    id: 'pickup-escalation',
    title: 'When nobody accepts a new pickup',
    blurb: 'Who gets told when a new pickup sits with no rider for too long.',
    shows: ['Ops app', 'Admin'],
    groups: [
      {
        fields: [
          { key: 'pickup_escalation_minutes', label: 'Alert after', unit: 'min', hint: 'Alert operators and admins when nobody accepts a new pickup for this many minutes. 0 = off.', def: '5', shows: ['Ops app', 'Admin'] },
          { key: 'ops_alert_emails', label: 'Also email', type: 'text', wide: true, hint: 'Also email these when nobody accepts a pickup. Blank = use the new-enquiry emails.', def: '', shows: ['Admin'] },
        ],
      },
    ],
  },
  {
    id: 'alarms',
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
    id: 'ops-versions',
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

  {
    id: 'home',
    title: 'Home screen cards',
    blurb: 'Which cards customers see on the app’s Home screen.',
    shows: ['Customer app'],
    groups: [
      {
        fields: [
          { key: 'home_active_order_with_banner', label: 'Active-order card when a banner is live', type: 'select', options: [['hide', 'Hide it (banner replaces it)'], ['below', 'Show it below the banner'], ['above', 'Keep it above the banner']], hint: 'The card that shows a customer’s current order.', def: 'hide' },
          { key: 'home_price_ticker_enabled', label: 'Price ticker', type: ON_OFF, hint: 'A slim row under the service tiles that rolls through item prices. Tapping it opens the price finder, where customers add items and book.', def: 'true' },
          { key: 'home_price_ticker_title', label: 'Ticker heading', type: 'text', maxlength: 40, hint: 'Small line above the rolling item.', def: 'What does it cost?', dependsOn: 'home_price_ticker_enabled' },
          { key: 'home_price_ticker_position', label: 'Where the ticker sits', type: 'select', options: [['booking', 'Under the booking card (first screen, replaces the coupon hint)'], ['services', 'Under the service tiles']], hint: 'Under the booking card keeps it on the first screen. An applied coupon still shows there; the coupon hint moves to the top strip and Offers.', def: 'booking', dependsOn: 'home_price_ticker_enabled' },
          { key: 'home_price_ticker_items', label: 'Items in the ticker', type: 'textarea', maxlength: 400, wide: true, hint: 'One per line or comma-separated, in order. Item name, optionally with its service: "Shirt @ Steam Press", "Saree @ Dry Clean". Prices always come from the service. Leave empty to show one item from each service.', def: '', dependsOn: 'home_price_ticker_enabled' },
          { key: 'home_price_ticker_seconds', label: 'Seconds per item', type: 'select', options: [['2', '2 seconds'], ['3', '3 seconds'], ['4', '4 seconds'], ['6', '6 seconds']], hint: 'Phones set to reduce motion show one item without rolling.', def: '3', dependsOn: 'home_price_ticker_enabled' },
          { key: 'savings_jar_enabled', label: 'Savings jar', type: ON_OFF, hint: 'Shows how much the customer has saved.', def: 'true' },
          { key: 'care_promise_enabled', label: 'Care promise card', type: ON_OFF, hint: 'A short promise about how we look after clothes.', def: 'true' },
          { key: 'care_promise_title', label: 'Care promise title', type: 'text', wide: true, maxlength: 80, hint: '', def: 'Pezvo care promise', dependsOn: 'care_promise_enabled' },
          { key: 'care_promise_text', label: 'Care promise text', type: 'textarea', maxlength: 400, hint: '', def: 'Every item checked, cleaned with care and returned on time. Not happy? Free re-clean.', dependsOn: 'care_promise_enabled' },
        ],
      },
    ],
  },
  {
    id: 'ribbon',
    title: 'Rewards ribbon',
    blurb: 'The gold bar at the bottom of the Home screen, just above the tab bar.',
    shows: ['Customer app'],
    special: 'ribbon-callout',
    groups: [
      {
        fields: [
          { key: 'home_rewards_ribbon_enabled', label: 'Show the rewards ribbon', type: ON_OFF, hint: 'Shows a waiting scratch card, today’s spin, or the text below.', def: 'true' },
          { key: 'home_ribbon_scratch_text', label: 'When a scratch card is waiting', type: 'text', wide: true, hint: '{n} becomes how many cards.', def: 'You have {n} scratch card(s) waiting', dependsOn: 'home_rewards_ribbon_enabled' },
          { key: 'home_ribbon_spin_text', label: 'When today’s spin is ready', type: 'text', wide: true, hint: 'Don’t type prizes here; the wheel shows them.', def: 'Your daily spin is ready', dependsOn: 'home_rewards_ribbon_enabled' },
          { key: 'home_ribbon_text', label: 'Otherwise', type: 'text', wide: true, hint: '{free_order} becomes e.g. “6th” from Rewards & wallet → Free order card. Blank hides the ribbon when there’s no spin or card.', def: 'Games, Pezvo Cash and your free {free_order} order', dependsOn: 'home_rewards_ribbon_enabled' },
        ],
      },
    ],
  },
  {
    id: 'festive',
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
    id: 'loyalty',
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
    id: 'map',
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
    id: 'versions',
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
    id: 'care-levels',
    title: 'Ironing levels & booking pop-up',
    blurb: 'The ironing levels (and their prices) customers pick from in the pop-up while booking.',
    shows: ['Customer app'],
    groups: [],
    special: 'care-levels',
  },

  {
    id: 'brand-logo',
    title: 'Brand logo',
    blurb: 'The Pezvo logo inside the customer app, ops app and invoices. The website and this portal show the same logo (built-in copy, updated on request).',
    shows: ['Customer app', 'Ops app', 'Bills & invoices'],
    groups: [],
    special: 'brand-logo',
  },

  {
    id: 'turnaround',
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
    id: 'urgent',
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
    id: 'charges',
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

  {
    id: 'gst',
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
    id: 'invoice',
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
    id: 'wallet',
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

  {
    id: 'rewards',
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
    ],
  },
  {
    id: 'coin-conversion',
    title: 'Convert old coins to Pezvo Cash',
    blurb: 'Coins are retired. Set the rate and message, save, then convert every customer’s coins to Pezvo Cash once.',
    shows: ['Customer app'],
    special: 'coin-conversion',
    groups: [
      {
        note: 'Coins are retired. Use “Convert all coins to Pezvo Cash” below once; customers keep using old app versions safely.',
        fields: [
          { key: 'coin_conversion_rate', label: 'Coins per ₹1', unit: 'coins', hint: '10 = 105 coins become ₹10 (rounded down per customer).', def: '10' },
          { key: 'coin_conversion_message', label: 'Message after converting', type: 'text', wide: true, maxlength: 300, hint: '{coins} and {rupees} are filled in.', def: 'Your {coins} coins are now ₹{rupees} in Pezvo Cash. Use it on your next order.' },
        ],
      },
    ],
  },

  {
    id: 'attribution',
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

  {
    id: 'festival',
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
    id: 'festival-page',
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
    id: 'support-contact',
    title: 'Support contact',
    blurb: 'The phone and email customers see on Help & Support in the app and on the website contact page.',
    shows: ['Customer app', 'Website'],
    groups: [
      {
        fields: [
          { key: 'contact_email', label: 'Support email', type: 'text', wide: true, hint: 'A mailbox someone reads, e.g. pezvo.official@gmail.com.', def: '' },
          { key: 'contact_phone', label: 'Support phone', type: 'text', hint: 'With country code, e.g. +919185057060 (also used for WhatsApp).', def: '' },
        ],
      },
    ],
  },
  {
    id: 'enquiry-emails',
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
    id: 'daily-summary',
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

  {
    id: 'integrations',
    title: 'Integrations',
    blurb: 'Keys for outside services the apps use, such as the AI booking assistant.',
    shows: ['Customer app'],
    special: 'secrets',
    groups: [],
  },
];


/**
 * Write-only secrets. The raw value never loads into the input; the server
 * only ever returns a masked hint (e.g. "••••ab12"). A value is sent only
 * when the admin types a new one, so re-saving never wipes the stored key.
 */
export const SECRET_FIELDS: Field[] = [
  { key: 'secret_anthropic_api_key', label: 'Anthropic API key', hint: 'For the AI booking assistant (Claude). Stored encrypted, never sent to the apps. Paste a new key to replace the saved one.', def: '', type: 'text', secret: true },
];

/** A shortcut to another admin page, shown on a category page or in search. */
export interface PageLink {
  label: string;
  route: string;
  fragment?: string;
  about: string;
  /** Permission needed to open it ("a|b" = either). */
  perm?: string;
  /** Extra words search should match. */
  words?: string;
}

export interface Category {
  /** URL part: /settings/{slug}. */
  slug: string;
  name: string;
  icon: string;
  about: string;
  /** Card ids, in page order. */
  sections: string[];
  /** Shortcut links to related pages (Offers & festivals). */
  links?: PageLink[];
}

export const CATEGORIES: Category[] = [
  {
    slug: 'business', name: 'Business & contact', icon: 'store',
    about: 'Who you are: contact details, tax, invoices and logo.',
    sections: ['support-contact', 'gst', 'invoice', 'brand-logo'],
  },
  {
    slug: 'orders', name: 'Orders & delivery', icon: 'truck',
    about: 'How long orders take, urgent pickup, minimum order and charges.',
    sections: ['turnaround', 'urgent', 'charges', 'care-levels', 'map'],
  },
  {
    slug: 'rewards', name: 'Rewards & wallet', icon: 'wallet',
    about: 'Pezvo Cash in rupees: cashback, refer & earn, games, free order.',
    sections: ['rewards', 'coin-conversion', 'loyalty', 'wallet'],
  },
  {
    slug: 'offers', name: 'Offers & festivals', icon: 'gift',
    about: 'Festival look on the website and the festive banner in the app.',
    sections: ['festival', 'festival-page', 'festive'],
    links: [
      { label: 'Coupons', route: '/coupons', perm: 'coupons.view', about: 'Discount codes' },
      { label: 'Gift cards', route: '/gift-cards', perm: 'coupons.view', about: 'Codes that add Pezvo Cash' },
      { label: 'Banners', route: '/banners', perm: 'banners.view', about: 'Big images in the app and website' },
      { label: 'Offer ribbons', route: '/offer-ribbons', perm: 'banners.view', about: 'Thin offer bar in the app' },
      { label: 'Welcome popup', route: '/welcome-popup', perm: 'marketing.manage', about: 'Popup for new visitors' },
    ],
  },
  {
    slug: 'customer-app', name: 'Customer app', icon: 'phone',
    about: 'Home screen cards, the rewards ribbon and app updates.',
    sections: ['home', 'ribbon', 'versions'],
  },
  {
    slug: 'ops', name: 'Ops app & alarms', icon: 'bell',
    about: 'Alarms, quiet hours, test orders, rider reminders and barcode tags.',
    sections: ['alarms', 'reminders', 'pickup-escalation', 'barcode', 'ops-versions'],
  },
  {
    slug: 'emails', name: 'Emails & alerts', icon: 'mail',
    about: 'Who gets the new-enquiry emails and the morning summary.',
    sections: ['enquiry-emails', 'daily-summary'],
  },
  {
    slug: 'marketing', name: 'Marketing & integrations', icon: 'link',
    about: '“How did you hear about us”, campaign tracking and API keys.',
    sections: ['attribution', 'integrations'],
  },
];

/** Pages search can also suggest (e.g. “referral” → Referrals to check). */
export const RELATED_PAGES: PageLink[] = [
  { label: 'Customers → Referrals to check', route: '/customers', perm: 'customers.view', about: 'Approve or reject referral rewards', words: 'referral refer earn friend approve check' },
  { label: 'Marketing sources', route: '/marketing/sources', perm: 'marketing.view', about: 'Which ads, salespeople and referrals bring customers', words: 'referral refer source campaign heard attribution utm install salesperson' },
  { label: 'Marketing channels', route: '/marketing/channels', perm: 'marketing.view', about: 'Tracked links, QR codes and spend', words: 'channel link qr salesperson campaign utm' },
  { label: 'Coupons', route: '/coupons', perm: 'coupons.view', about: 'Discount codes', words: 'coupon promo code discount offer' },
  { label: 'Gift cards', route: '/gift-cards', perm: 'coupons.view', about: 'Codes that add Pezvo Cash', words: 'gift card wallet pezvo cash' },
  { label: 'Banners', route: '/banners', perm: 'banners.view', about: 'Big images in the app and website', words: 'banner image festive festival offer' },
  { label: 'Offer ribbons', route: '/offer-ribbons', perm: 'banners.view', about: 'Thin offer bar in the app', words: 'ribbon offer ticker strip' },
  { label: 'Customer reviews', route: '/reviews', perm: 'marketing.view', about: 'Real customer reviews shown on pezvo.in', words: 'review testimonial rating google stars feedback' },
  { label: 'Welcome popup', route: '/welcome-popup', perm: 'marketing.manage', about: 'Popup for new visitors', words: 'welcome popup new customer' },
  { label: 'Send notification', route: '/broadcast', perm: 'marketing.manage', about: 'Message every customer', words: 'notification push message broadcast' },
  { label: 'Prices', route: '/catalog/pricing', perm: 'settings.manage', about: 'Price per item for each service', words: 'price rate cost item garment' },
  { label: 'Services & items', route: '/catalog', perm: 'settings.manage', about: 'Services, garments, care levels', words: 'service garment item care ironing level' },
  { label: 'Pickup slots', route: '/slots', perm: 'slots.view', about: 'Pickup times customers pick', words: 'slot pickup time window' },
  { label: 'Service areas', route: '/service-zones', perm: 'zones.view', about: 'Pincodes and areas we serve', words: 'pincode area zone city service' },
  { label: 'Care terms', route: '/care-terms', perm: 'marketing.manage', about: 'Care terms customers accept', words: 'care terms damage policy' },
  { label: 'Staff & logins', route: '/staff', perm: 'staff.view', about: 'Ops app logins', words: 'staff login rider ops' },
  { label: 'Admin users', route: '/users', perm: 'roles.manage', about: 'Who can sign in to this admin', words: 'user admin login sign in' },
  { label: 'Roles & access', route: '/roles', perm: 'roles.manage', about: 'What each admin role can see', words: 'role permission access' },
  { label: 'App error log', route: '/error-logs', perm: 'settings.manage', about: 'Crashes and errors from the apps', words: 'error crash bug log' },
  { label: 'Customer list', route: '/customers', perm: 'customers.view', about: 'Find a customer, mark a test customer', words: 'customer test wallet pezvo cash' },
];

/** "Also here" shortcuts on the Settings home. */
export const ALSO_HERE: PageLink[] = [
  { label: 'Admin users', route: '/users', perm: 'roles.manage', about: '' },
  { label: 'Roles & access', route: '/roles', perm: 'roles.manage', about: '' },
  { label: 'App error log', route: '/error-logs', perm: 'settings.manage', about: '' },
  { label: 'Prices', route: '/catalog/pricing', perm: 'settings.manage', about: '' },
  { label: 'Pickup slots', route: '/slots', perm: 'slots.view', about: '' },
  { label: 'Service areas', route: '/service-zones', perm: 'zones.view', about: '' },
  { label: 'Coupons', route: '/coupons', perm: 'coupons.view', about: '' },
  { label: 'Banners', route: '/banners', perm: 'banners.view', about: '' },
];

/** The one card people with only alarms.settings may open. */
export const ALARMS_SECTION = 'alarms';

/**
 * Old links (#shop, ?tab=orders, #coins…) and every card id still land on the
 * right card. Values are a card id, or "card--group" for one group in a card.
 */
export const OLD_IDS: Record<string, string> = {
  orders: 'charges', operations: 'barcode', billing: 'invoice',
  shop: 'barcode', tags: 'barcode', garment: 'barcode',
  riders: 'reminders', reminder: 'reminders', escalation: 'pickup-escalation',
  quiet: 'alarms--quiet-hours-alarm-off-at-night', 'test-orders': 'alarms--test-orders',
  tax: 'gst', referral: 'rewards--refer-earn', coins: 'coin-conversion', 'pezvo-cash': 'rewards',
  cashback: 'rewards--cashback', games: 'rewards--games', 'scratch-cards': 'rewards--scratch-cards',
  'golden-hour': 'rewards--golden-hour', streak: 'rewards--daily-check-in', 'gift-cards': 'wallet',
  enquiries: 'enquiry-emails', leads: 'enquiry-emails', contact: 'support-contact', logo: 'brand-logo',
  'free-order': 'loyalty', festive: 'festive', connections: 'integrations',
};

/** Chip colour per place. */
export const WHERE_CLASS: Record<Where, string> = {
  'Customer app': 'w-cust', 'Ops app': 'w-ops', 'Website': 'w-web', 'Bills & invoices': 'w-bill', 'Admin': 'w-admin',
};

/** Anchor id for a titled group inside a card: "rewards--refer-earn". */
export function groupAnchor(sectionId: string, title: string): string {
  return `${sectionId}--${title.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '')}`;
}

export const SECTION_BY_ID = new Map(SECTIONS.map((s) => [s.id, s] as const));
export const CATEGORY_OF_SECTION = new Map(CATEGORIES.flatMap((c) => c.sections.map((id) => [id, c] as const)));
export const ALL_FIELDS: Field[] = SECTIONS.flatMap((s) => s.groups.flatMap((g) => g.fields));
export const SECTION_OF_KEY = new Map<string, Section>([
  ...SECTIONS.flatMap((s) => s.groups.flatMap((g) => g.fields.map((f) => [f.key, s] as const))),
  ...SECRET_FIELDS.map((f) => [f.key, SECTION_BY_ID.get('integrations')!] as const),
]);

/**
 * Where an old link or anchor goes: category slug + anchor (card or group id).
 * Returns null for anything unknown.
 */
export function resolveAnchor(raw: string): { slug: string; anchor: string } | null {
  let h = (raw || '').trim().toLowerCase().replace(/^#/, '');
  if (!h) return null;
  if (!SECTION_BY_ID.has(h) && !h.includes('--')) h = OLD_IDS[h] ?? h;
  const sectionId = h.split('--')[0];
  const cat = CATEGORY_OF_SECTION.get(sectionId);
  return cat ? { slug: cat.slug, anchor: h } : null;
}

/** Turn a stored value into what the form shows (same rules as before). */
export function normalise(f: Field, raw: string | undefined): string {
  let v = raw == null || (f.type === 'bool' && raw.trim() === '') ? f.def : raw;
  if (f.type === 'bool') v = v.trim().toLowerCase() === 'true' ? 'true' : 'false';
  if (f.type === 'select') {
    v = v.trim().toLowerCase();
    if (!f.options!.some((o) => o[0] === v)) v = f.def;
  }
  return v;
}

/** How a value reads in words: On/Off, the option label, or the raw text. */
export function display(f: Field, v: string): string {
  if (f.type === 'bool') return v === 'true' ? 'On' : 'Off';
  if (f.type === 'select') return f.options?.find((o) => o[0] === v)?.[1] ?? v;
  if (v === '') return 'blank';
  return f.unit && (f.type ?? 'number') === 'number' ? `${v} ${f.unit}` : v;
}

/**
 * The checks the old page ran before saving, unchanged. Returns the first
 * problem and the key to focus. `has` limits checks to keys being saved so a
 * card someone can't edit never blocks them.
 */
export function validate(m: Record<string, string>, has: (key: string) => boolean = () => true): { msg: string; key: string } | null {
  const bool = (k: string) => m[k] === 'true';
  const whole: [string, string][] = [
    ['golden_hour_rupees', 'Golden hour bonus'], ['referral_reward_rupees', 'Referral reward'],
    ['referral_friend_reward_rupees', 'Friend’s referral reward'], ['game_max_rupees_per_play', 'Most one play can win'],
    ['game_max_rupees_per_day', 'Most games can win in a day'], ['game_max_plays_per_day', 'Plays per game per day'],
    ['referral_reminder_days', 'Reminder days'], ['coin_conversion_rate', 'Coins per ₹1'],
  ];
  for (const [key, label] of whole) {
    if (!has(key)) continue;
    const n = Number(m[key]);
    if (!Number.isInteger(n) || n < 0 || n > 10000) return { msg: `${label} must be a whole number between 0 and 10000.`, key };
  }
  if (has('coin_conversion_rate') && Number(m['coin_conversion_rate']) < 1) return { msg: 'Coins per ₹1 must be at least 1.', key: 'coin_conversion_rate' };
  if (has('cashback_percent')) {
    const pct = Number(m['cashback_percent']);
    if (!(pct >= 0 && pct <= 100)) return { msg: 'Cashback must be between 0 and 100%.', key: 'cashback_percent' };
  }
  if (has('streak_rewards_rupees')) {
    try {
      const days = JSON.parse(m['streak_rewards_rupees'] || '');
      if (!Array.isArray(days) || days.length === 0 || days.length > 31 || days.some((d: unknown) => typeof d !== 'number' || d < 0 || d > 10000 || !Number.isInteger(d)))
        throw new Error();
    } catch {
      return { msg: 'Daily check-in must look like [1,1,2,2,3,5,10] (whole rupees, up to 31 days).', key: 'streak_rewards_rupees' };
    }
  }
  if (has('scratch_prizes')) {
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
  }
  for (const f of ALL_FIELDS) {
    if (!has(f.key)) continue;
    if ((f.type ?? 'number') === 'number' && `${m[f.key]}`.trim() !== '' && !Number.isFinite(Number(m[f.key])))
      return { msg: `${f.label} must be a number.`, key: f.key };
  }
  const tiles = (m['map_tile_url'] || '').trim();
  if (has('map_tile_url') && tiles && !(tiles.startsWith('https://') && ['{z}', '{x}', '{y}'].every((t) => tiles.includes(t))))
    return { msg: 'Map tile address must start with https:// and contain {z}, {x} and {y}.', key: 'map_tile_url' };
  const starts = (m['festive_banner_starts'] || '').trim();
  const ends = (m['festive_banner_ends'] || '').trim();
  if ((has('festive_banner_starts') || has('festive_banner_ends')) && starts && ends && starts > ends)
    return { msg: 'Festive banner end date must be on or after the start date.', key: 'festive_banner_ends' };
  if ((has('festive_banner_enabled') || has('festive_banner_title')) && bool('festive_banner_enabled') && !(m['festive_banner_title'] || '').trim())
    return { msg: 'The festive banner needs a title while it is switched on.', key: 'festive_banner_title' };
  if ((has('care_promise_enabled') || has('care_promise_text')) && bool('care_promise_enabled') && !(m['care_promise_text'] || '').trim())
    return { msg: 'The care promise needs some text while it is switched on.', key: 'care_promise_text' };
  return null;
}
