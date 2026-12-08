# Garment tags (pilot)

Every physical garment gets its own tag and history. A billing line with
quantity 3 becomes 3 garments, each with a unique code like `G-7KQ2M`. Booking,
billing, payment, rider and customer flows are unchanged.

**Built so far:** garment IDs, intake count check, tag creation, print preview,
camera/typed/handheld scanning, release into processing, and the server checks
that stop a tagged order from going Ready before its garments pass.

**Not built yet:** station moves (sort, wash, dry, iron, fold), process batches,
quality check (QC), packing, admin web views and the customer timeline. Until
QC and packing exist, a tagged order can go Ready once every tag is scanned,
every garment is released and nothing is on hold.

## Operator guide: receive → tag → scan → release

1. Verify the rider drop code as usual, then open **Verify Facility Intake**.
2. Tap **Tag each garment** (or **Tag garments to receive**).
3. **Count.** Count each line in the bag and tap **Confirm counts**.
   - If a count differs, it is logged. The bill does not change.
   - To change the bill, tap **Edit bill**, then count again.
   - Otherwise tap **Resolve…** and write what happened.
4. **Create tags.** One tag per piece on the bill. Tapping it twice never
   makes extra tags.
5. **Tap a garment** to add colour, care notes, intake condition and a photo.
   - For a set cleaned in parts (suit jacket + trousers), use **Add part**. The
     part gets its own tag but doesn't count against the quantity.
   - **Void tag** is only possible before release, and needs a reason. The
     voided tag stays in history.
6. **Print.** Pick the label size and tap **Print**. Printing does not prove a
   label exists.
7. **Attach & scan.** Attach each tag, then scan it. Only tags of this order are
   accepted. A tag from another order, a voided tag or an unknown code shows
   the reason.
   - Lost or smudged label: **Reprint…**. It's the same garment and code, a
     reason is required, and the new label must be scanned again.
8. **Release.** When every tag is scanned, tap **Release**. The order moves to
   *At facility* and the garments to *Received*.

**Scanner tab:** **Receive Order → Camera scan** opens any garment's details:
- where it is and who last handled it
- its next step
- its full history

A scan never changes anything by itself.

## Shop laptop / tablet: Admin web → Facility desk

The whole intake flow also runs in the admin web app, so the shop can use a
laptop or tablet and keep phones free for riders.

- **Desk home** (`/facility`):
  - one scan box (USB barcode scanner, tablet camera, or typing)
  - the rider handover code
  - the queue: Awaiting intake / In cleaning / Ready
- **Order page:**
  - count the bag and resolve differences
  - edit the bill
  - create tags, add colour, care notes, condition and a photo
  - add parts, void a tag
  - print labels on the computer's label printer
  - stick and scan each tag (fast scans are queued in order), release
  - move through At facility → Washing → Ironing → Ready
- **Garment page:** where the garment is, who handled it last, its full
  history, reprint.
- **Languages:** English, हिंदी, मराठी. The switch is at the top right and is
  remembered on that device. All on-screen messages are translated. Rare
  server errors show a translated line plus the server's English text.
- **Printing:** labels open in a print window sized to the label stock
  (50×25 mm by default). After printing, staff answer **"Did every label print
  clearly?"**, and that answer is what gets recorded, not the print click.
  This works with any label printer that has a driver on the computer
  (TSC / Zebra USB).
- **Who can use it:**
  - Admins can.
  - For shop staff, create a role in **Roles & Access** with only the
    **Facility desk** permission and add their email.
  - Other admin-panel roles (e.g. Telecaller) can no longer use the facility
    API.


Facility staff, Operator and Admin can use every garment endpoint. Every lookup
needs a staff login, so knowing a tag code gives nothing. Releasing a hold and
supervisor overrides come with QC.

**Decision needed:** there is no Supervisor role today.

## Install as an app (PWA): "Pezvo Desk"

The admin web app can be installed on the shop laptop or tablet. It then opens
in its own window, with an icon, straight on the Facility desk.

- **Laptop (Chrome/Edge):** open the admin site, go to Facility desk and click
  **Install app** (or the install icon in the address bar).
- **Android tablet (Chrome):** menu, then **Install app** / **Add to Home screen**.
- **iPad (Safari):** Share, then **Add to Home Screen**. The desk shows this hint.

Notes:
- It still needs internet; nothing is saved offline. The desk shows a banner when offline.
- When a new version is deployed, a bar says "A new version is ready" with
  **Reload now**. It never reloads by itself, so a half-done intake is safe.
- Camera scanning, USB/Bluetooth scanners and label printing work the same as in the browser.
- The service worker runs only in production builds (not `ng serve`).

## Switching it on (pilot)

Go to **Admin → Settings → Garment tags (pilot)**:

| Value | Effect |
|---|---|
| `off` (default) | Not used. |
| `optional` | Staff can tag an order at intake. The normal accept still works for untagged orders. |
| `required` | Orders at intake must be tagged before accept-intake or Washing/Ironing. |

Which orders can join:
- Orders still at **Picked up**, or at facility intake (*At facility*, walk-ins).
- Orders already in processing, ready, out for delivery or delivered are never
  added.
- Old orders are left untouched, and no history is made up for them.

Once an order is tagged it stays gated, even if the setting goes back to `off`.
Every path that can make it Ready or send it out runs the same server check:
- facility stage change
- reset-to-ready
- dispatch
- self-deliver
- rider accepting the delivery
- admin status change

Editing items is blocked while active tags exist.

**Suggested pilot:**
1. Week 1: `optional` on walk-in orders only. One person tags, and you check
   timings.
2. Week 2: `optional` for all intake.
3. Then `required`, once labels and attachment are proven in the wash.

**Turning it off / recovery:**
- Set `off`. New orders stop joining.
- Already tagged orders finish their tagged journey. Nothing is deleted.
- If a tagged order is stuck, open it in the app: the "Before release" list,
  or the error from the stage change, names exactly what's missing.

## Tags

- **QR content:** `pezvo:v1:piece:<32-hex id>`. A type plus an opaque ID only,
  with no name, phone, address or status, so the same tag works for the whole
  journey.
- **Reserved for later:** `bag`, `batch`, `package` and `location`. The scanner
  already reports these as "not in use yet".
- **Printed text:** PEZVO, piece code (large), order number, short
  description + colour, and the service abbreviation (W+I, W+F, IRON, SPEC).
- **Label sizes:** 50×25 (default), 50×30, 40×30 and 38×25 mm. The setting is
  saved per phone. The PDF has one page per label.

## Printer integration and hardware still needed

The printer code is behind `TagPrinter` in
`operations_app/lib/features/garments/printing/tag_printer.dart`. Two
development adapters exist, both clearly labelled "preview":
- `system-print-dialog`: the phone's AirPrint / Android print service.
- `pdf-share`: shares the label PDF.

**Not chosen or tested yet:**
- Label printer model and connection (Bluetooth / Wi-Fi / USB). A production
  adapter (for example the vendor SDK or ZPL/TSPL over Bluetooth) gets added
  as a new `TagPrinter`.
- **Laundry-rated** label stock, with matching ribbon or ink. Paper labels will
  not survive washing.
- How tags attach (safety pin, loop tag, heat-seal) for each garment type.
- Camera reading of a real tag after washing and ironing.
- Handheld scanners in keyboard mode. The app accepts their input but they are
  untested.

## What was tested, and how

| Check | Status |
|---|---|
| Server rules: 19 Postgres-backed tests in `api.Tests`, plus 22 route and tag-format checks | Automated, passing |
| Full journey over HTTP on the local API (count difference → recount → create → old endpoints refused → print → retry → scans → release → stage moves) | Run locally, passing |
| Ops screens rendered with sample data (`operations_app/test/garments`, goldens) | Automated, passing |
| Label layout | Development preview only (PDF rendered to PNG) |
| Camera scanning on a real phone | **Not yet tested** |
| Physical label printer, label stock, handheld scanner | **Not yet tested** |

Run the tests:
- Backend: `cd api.Tests && dotnet test` (needs local Postgres; set
  `PEZVO_TEST_PG` to point elsewhere).
- Ops app: `cd operations_app && flutter test`.
