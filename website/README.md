# PEZVO — Freshness, Delivered.

PEZVO's premium laundry and dry-cleaning website, built with Next.js 15.5.18, React 19 and TypeScript. This repository contains the standalone marketing website, its media, configuration templates and tests.

## Run locally

```sh
git clone https://github.com/Harshalp4/pezvo.git
cd pezvo
npm ci
npm run dev
```

Open http://localhost:3100. Dependencies and build output are not committed. If an existing local workspace uses a `node_modules` symlink, remove that symlink with `unlink node_modules` before running `npm ci`.

```sh
npm run typecheck
npm run test
npm run build
npm run start
```

Do not run development and a production build against the same `.next` directory concurrently.

## Implemented

- Exact supplied PEZVO raster wordmark and icon, consistent teal/aqua/ivory identity, favicon, Apple icon, metadata, social preview, sitemap and search-engine brief.
- Four-scene hero: licensed ironing and white-shirt steaming videos plus two photographic scenes, with progress, manual controls, touch navigation, visibility pause, blocked-playback poster fallback and reduced-motion support. Hover/focus holds slide rotation while the active film keeps playing; the explicit pause control stops both.
- Original homepage, services, searchable item-level pricing, care process, story, contact/coverage, gallery, business, FAQ and pickup pages.
- Journal articles, optional content/enquiry integration, festive route and legacy redirects retained in the new shell.
- Real existing catalogue identifiers and price calculations preserved. No invented reviews, ratings, subscriptions or new checkout.
- PEZVO versions of the supplied boutique and delivery photos. Gallery identifies these as brand concepts, not photographs of actual premises.
- Existing lead payload and fallback delivery behavior preserved with explicit PEZVO configuration. Input validation, unavailable-system errors and mocked delivery regression checks added.

## Configuration and launch

Copy `.env.example` to `.env.local` and set only approved PEZVO destinations. There is deliberately no default production API or invented brand domain.

- `NEXT_PUBLIC_PEZVO_API_BASE_URL`: the PEZVO API (`https://api.pezvo.in`), the single source of truth. Prices/services (`/api/services`), zones (`/api/service-zones/*`), contact phone/email, opening hours, turnaround hours and express charge (`/api/config`), offers (`/api/festival`, `/api/banners?surface=web`, `announcement_text`) are fetched server-side with 5-minute ISR. Blank or unreachable shows the mirror in `src/lib/fallback.ts` (the only fallback); lead submission and live coverage checks then return truthful unavailable responses.
- `NEXT_PUBLIC_SITE_URL`: verified canonical origin. Blank keeps the preview out of search engines.
- Enquiries: the callback modal, `/enquire` and the bulk/commercial form all post to `/api/lead`, which relays the exact `CreateLeadRequest` to `POST /api/leads` (PEZVO admin → Website enquiries) and reports success only when the API confirms it.
- Contact email, social and app-store links are optional. Legacy brand profiles are not shown. Phone numbers and street address were retained from the source business configuration.
- `REVORA_CONTENT_FEED_URL` optionally feeds `/insights` articles. There is no Revora enquiry route any more.

Before launch: confirm the operator/legal policies, phone/address ownership for PEZVO, rates/coverage, production domain and separate backend routing. If sharing the existing backend, implement brand/tenant isolation server-side first. The preserved lead API does not itself enforce brand tenancy; its `source` field is attribution, not isolation. No customer accounts, orders, payment configuration, production database or live deployment were changed.

Use the existing Next-compatible deployment pipeline for this project after configuration and approval. `npm run build` produces `.next`. Do not overwrite the existing deployment. No hosting or production deployment was performed here.

## Remaining media

Scenes 1 and 2 use real ironing and white-shirt steaming footage. Scenes 3 and 4 use supplied/edited collection and delivery photos. `docs/ASSETS.md` includes source credits, encoding details and two remaining video prompts with integration paths. No paid video generation was started.

See `docs/AUDIT.md` and `docs/VERIFICATION.md` for the audit and checks.

### Bulk and commercial enquiries

On `/contact`, the original contact details and personal-pickup callback panel appear first. The bulk enquiry form sits in a separate section below them, with single-column fields on small phones.

`BusinessEnquiryForm` on `/contact` and `/business` sends the enquiry to PEZVO's lead API through `/api/lead` (source `website-business` or `website-bulk`; organisation, email and requirements travel in `notes`). It shows a confirmation only after the API saves the lead, then offers an optional WhatsApp follow-up. `/business` selects commercial care and requires an organisation name. Validation and message-preservation checks run with `npm test`.

### Photographic care journey

The homepage and `/how-it-works` share `CareJourney`: four continuously visible chapters with existing PEZVO care photography. On desktop, a sticky photograph crossfades as each chapter enters the reading area. Tablets and phones show each photograph directly with its copy. There are no tabs, timers, hidden explanations or scroll hijacking. Reduced-motion preferences disable transitions. The dedicated page adds pickup preparation, practical FAQs and links to coverage, pricing and commercial enquiries. This is a service explanation, not live order tracking.

Design review: `docs/research/laundrywala-2026-11-29.md`.
