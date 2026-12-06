# Offer ribbons: spec

Approved wireframe: https://claude.ai/artifact/167TQsUMRY7vsJ5fMAZB1a (page "Round 2"; Round 1 holds the admin wireframe).

## What it is

An admin-managed text offer that the customer app shows on several screens. It has these parts:

- a slim **top ribbon**, or a **gold ticket** on Home
- a **ticker** when 2 or more ribbons are live for a screen
- a **side "OFFERS" tab** with a sheet
- **corner sashes** (diagonal ribbons) on cards
- an **unlock bar** toward the coupon's minimum order
- a **next-order card** on order tracking

Every placement reads the same data.

## Rules

- **One ribbon per screen.** If 2 or more are live for a screen, show them as one ticker, never stacked bars.
- **Applied state.** When `flow.couponCode == ribbon.code`, the ribbon turns green ("CODE applied · saving up to ₹X"). On Summary it shows the real saving.
- **Hiding.** ✕ (only when `dismissible`) hides that ribbon on that device until the next local day. If the ribbon's `version` changes, it shows again.
- **Countdown.** Only when `showCountdown` is set and `endsAt` is within 7 days. It counts to `endsAt`, computed against `serverNow`.
- **Unlock bar.** Only when the linked promo has `minOrderAmount > 0` and the basket subtotal is below it: "Add ₹X more to use CODE".
- **No discount on a running order.** Order tracking only shows ribbons an admin explicitly put on `orders` / `order_card`.
- **Motion.** The shine, ticker scroll and stamp respect reduced motion (`MediaQuery.disableAnimations`), and the ticker has a pause button.
- **Accessibility.** Tap targets are at least 44px, and every ribbon has a semantics label.

## API

### Entity `OfferRibbon` (new table `OfferRibbons`)

| field | type | notes |
|---|---|---|
| Id | Guid | |
| Text | string(90) | required, ribbon line |
| PromoCodeId | Guid? | links to `PromoCodes`; its code is exposed only while the promo is live (active, started, not expired) and, for a logged-in user, not used up (same rule as GET /api/promos) |
| ActionType | string(10) | `apply_code` (default) \| `route` \| `url` \| `none`. `apply_code` needs PromoCodeId |
| ActionValue | string(300)? | route from `BannerPolicy.AppRoutes` keys, or an https URL |
| Style | string(10) | `gold` (default) \| `teal` \| `cream` |
| HomeStyle | string(10) | `ribbon` (default) \| `ticket` |
| TicketTitle | string(30)? | e.g. "20% OFF" (ticket only) |
| TicketSubtitle | string(70)? | e.g. "First order · up to ₹150 · till 31 Dec" |
| Screens | string(120) | csv of `home,services,summary,orders,order_card,profile,rewards`; at least one |
| ShowSideTab | bool | side OFFERS tab on Home lists this ribbon |
| CornerLabel | string(14)? | sash text, e.g. "SAVE 20%"; null = no sashes |
| CornerServiceIds | string(2000)? | csv of service Guids, or `all` |
| CornerOnBookCard | bool | big sash on the Home "book a pickup" card |
| CornerOnRewardsCard | bool | sash on the coins/wallet card (Profile + Rewards) |
| Audience | string(10) | `everyone` (default) \| `new` (0 delivered/active orders) \| `returning` |
| StartsAt / EndsAt | DateTime? | UTC |
| ShowCountdown | bool | |
| Dismissible | bool | default true |
| DisplayOrder | int | |
| IsActive | bool | default true |
| CreatedAt / UpdatedAt / CreatedByAdminId / UpdatedByAdminId | | audit like Banner |

Add an EF configuration, a DbSet and a migration (`AddOfferRibbons`).

### Public: `GET /api/offer-ribbons`

- Anonymous allowed; reads the user if a bearer token is present.
- Returns `{ serverNow, items: [...] }` ordered by DisplayOrder, live only: `IsActive`, inside the date window, and the audience matches. Anonymous users count as `new`.
- If a linked promo is no longer live or is used up, drop the code. An `apply_code` ribbon without a live code is skipped.
- Each item has these fields:
  - `id`, `version` (UpdatedAt ?? CreatedAt ticks), `text`
  - `code`, `minOrderAmount`, `maxDiscountAmount`, `discountType` ("percent" | "flat" | other), `discountValue`
  - `actionType`, `actionValue`, `style`, `homeStyle`, `ticketTitle`, `ticketSubtitle`
  - `screens` (string[]), `showSideTab`
  - `cornerLabel`, `cornerServiceIds` (string[], or ["all"]), `cornerOnBookCard`, `cornerOnRewardsCard`
  - `endsAt` (the earlier of ribbon EndsAt and promo ExpiresAt), `showCountdown`, `dismissible`

### Admin: `/api/admin/offer-ribbons`

- Endpoints: GET list, GET {id}, POST, PUT {id}, PATCH {id}/pause, PATCH {id}/resume, DELETE {id}, and GET /options (routes, screens, styles).
- RBAC: the path contains `/admin/banner`? No. Add a mapping so `/admin/offer-ribbons` uses `banners.view` / `banners.manage`.
- Validation:
  - lengths as in the table
  - known enums
  - screens non-empty
  - `apply_code` requires PromoCodeId of an existing promo
  - `url` must be https
  - `route` must be in `BannerPolicy.AppRoutes`
  - EndsAt after StartsAt
  - CornerServiceIds must be Guids of existing services, or `all`

## Admin portal (Angular)

- New page "Offer ribbons" under Marketing, next to Banners, route `/offer-ribbons`, same RBAC as banners.
- The list shows status (Live / Scheduled / Paused / Ended), text, code, screens, dates, and pause/resume, edit and delete actions.
- The editor follows the Round 1 "Admin" wireframe:
  1. **Offer:** text, coupon (dropdown of promo codes from the existing promo-code admin API), on tap.
  2. **Placement:** home style ribbon or ticket (plus ticket title and subtitle), side tab, corner sash label, services multi-select or All, sash on the book card, sash on the coins card.
  3. **Screens:** checkboxes, with "All screens" as a shortcut that ticks home, services, summary, orders, profile, rewards; plus the order-tracking card.
  4. **Schedule and audience:** dates, audience, countdown, customer can hide, colour.
- A live phone preview mirrors the choices.

## Customer app (Flutter)

- **Data:** `offerRibbonsProvider` (Riverpod, refreshed on app resume and when the account changes) from `GET /api/offer-ribbons`. Filter `forScreen(screen)`, and drop ribbons hidden today (shared_preferences key per id+version).
- **Widgets** (new folder `lib/features/offers/`):
  - `OfferRibbonBar(screen:)` shows one ribbon, a ticker for 2 or more, the green applied state and the countdown chips.
  - `OfferTicket` is the Home ticket style, with claim → stamp.
  - `OfferSideTab` plus a sheet listing all side-tab ribbons with APPLY.
  - `CornerSash(label:, color:, size:)` is a reusable diagonal ribbon (ClipRRect plus a rotated band).
  - `UnlockBar(subtotal:)` is the bar toward the coupon minimum.
  - `NextOrderCard` is the order-tracking dashed card for `order_card` ribbons.
- **Tap:**
  - `apply_code` sets `createOrderFlowProvider.setCouponCode(code)`, shows a snackbar, then goes to booking (`/order/summary` if an address exists, else the services screen).
  - `route` uses context.push.
  - `url` uses url_launcher.
- **Placement:**

  | Screen | What shows |
  |---|---|
  | Home | ribbon or ticket at top; sash on the book card and on matching home service tiles; side tab |
  | Services list (and the service screens) | ribbon; sash on matching service cards |
  | Order summary | ribbon (green when applied); unlock bar near the coupon box |
  | Order tracker and order detail | ribbon for `orders`; `NextOrderCard` for `order_card` |
  | Profile and Rewards | ribbon; sash on the coins/wallet card |

- **Colours:** gold `#D4A35B` on `#30200B` text, teal `#044F60` with `#F2D9B0` accents, cream `#F5EBDC` on `#5A3F17`, applied green `#E3F2EA` on `#0B5A33`. It must work in dark mode too (use context.colors where needed).
- **Tests:** a widget test for `OfferRibbonBar` (single, ticker, applied, dismiss) and `CornerSash`.
