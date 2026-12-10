# PEZVO deployment

This repository contains the standalone Next.js marketing website. Backend,
administration and mobile applications are separate projects and are not deployed
by these instructions.

## Build and run

```sh
npm ci
npm test
npm run build
npm run start
```

The start script serves the production build on `$PORT` (3100 locally). Use a hosting platform
that supports Next.js server routes; a static-only host cannot run the enquiry
and coverage endpoints. Do not run a development server and a build against the
same `.next` directory simultaneously.

## Environment

Use `.env.example` as the configuration reference. Keep real credentials in the
hosting provider's environment settings or an ignored local environment file.

| Variable | Purpose |
|---|---|
| `NEXT_PUBLIC_SITE_URL` | Verified PEZVO canonical origin. Blank keeps the preview out of search engines. |
| `NEXT_PUBLIC_PEZVO_API_BASE_URL` | PEZVO API (`https://api.pezvo.in`). Single source of truth for services/prices, zones, public config (contact, hours, turnaround), banners and festival; destination of every enquiry (`POST /api/leads`). Inlined at build time. |
| `NEXT_PUBLIC_CONTACT_EMAIL` and social/app URL variables | Verified PEZVO profile destinations; the email is a fallback when the API has no `@pezvo.in` contact_email. |
| `REVORA_CONTENT_FEED_URL` | Optional read-only article feed for `/insights`. Enquiries never go to Revora. |

API data is cached for 5 minutes (ISR). With no API configured or reachable, the
website displays the static mirror in `src/lib/fallback.ts` (the only fallback) and clearly
reports live coverage and enquiry submission as unavailable. It does not claim
that a booking was completed. The enquiry form requests a callback; it is not a
customer account, checkout or payment flow.

## Render

`render.yaml` (repo root) defines the `pezvo-web` Node web service: root
directory `website`, build `npm ci && npm run build`, start `npm run start`,
Node from `package.json` engines. All browser traffic stays on the website
origin (`/api/lead`, `/api/service-area`, `/api/zones` relay server-side), so
the API needs no CORS entry for the site.

## Before publishing

- Confirm PEZVO's domain, business contact details, current rates, coverage and legal policies.
- Set the real `contact_phone` and an `@pezvo.in` `contact_email` in PEZVO admin → Settings. Seed placeholders are ignored and the fallback numbers are shown instead.
- If sharing an existing business backend, implement brand/tenant isolation server-side. Attribution fields alone do not provide tenancy.
- Review media credits in `docs/ASSETS.md`. Stock footage and generated brand concepts are illustrative rather than records of PEZVO premises or staff.
- Run the build and check the homepage, pricing, services and enquiry error/success states on desktop and mobile.

Pushing this repository does not deploy the website or apply database migrations.
