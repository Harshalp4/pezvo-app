# Pezvo

Premium Laundry & Dry Cleaning. *Freshness, Delivered.*

Pezvo is a rebranded copy of the PRESSO platform. It runs as a **separate brand with its own
database, storage, Firebase project, and store listings**. Nothing here points at PRESSO
production. Every secret was removed on copy and must be supplied for Pezvo.

| Folder | What it is | Stack | Run locally |
|---|---|---|---|
| `api/` | Backend API (`Pezvo.API`) | .NET 10, PostgreSQL, EF Core | `dotnet run` |
| `admin/` | Admin portal | Angular 18 | `npm install && npx ng serve` |
| `customer_app/` | Customer mobile app (`com.pezvo.customer`) | Flutter | `flutter run --dart-define-from-file=config/pezvo.local.json` |
| `operations_app/` | Rider & facility staff app | Flutter | `flutter run` |
| `website/` | Marketing site | Next.js | `npm install && npm run dev` (port 3100) |
| `ecc/` | Execution Control Center (internal tracker) | Next.js, SQLite/Turso | `npm install && npm run seed && npm run dev` |
| `brand/identity/` | Logo, colours, fonts, brand guide | | |

## Brand tokens

Deep teal `#044F60` · Fresh aqua `#29B6C4` · Champagne gold `#D4A35B` · Warm ivory `#F7F5EF` ·
Slate teal `#617B80` · Font: Rubik. Full guide in `brand/identity/editable/brand-identity.md`.

## Before first launch, provision these for Pezvo

API (set as environment variables, never commit them):

| Setting | Env var |
|---|---|
| Postgres (new, empty DB; migrations create schema + seed) | `ConnectionStrings__DefaultConnection` |
| JWT signing secret (32+ chars) | `JwtSettings__Secret` |
| Azure Blob storage (new account/container `pezvo`) | `AzureStorage__ConnectionString` |
| Firebase project (push) + service account file | `Firebase__ProjectId`, `firebase-service-account.json` |
| MSG91 OTP sender/template with Pezvo name | `Msg91__AuthKey`, `Msg91__TemplateId` |
| Resend email (verified Pezvo domain) | `Email__ResendApiKey`, `Email__FromAddress` |
| Google / Apple sign-in client IDs | `Google__WebClientId`, `Apple__BundleId` |
| Razorpay | `RazorpaySettings__KeyId`, `__KeySecret`, `__WebhookSecret` |
| Admin break-glass password | `AdminAuth__Password` |
| CORS (admin + website origins) | `CorsOrigins__0`, `CorsOrigins__1` |

Apps:

- Register `com.pezvo.customer` and the operations app ID in Play Console / App Store Connect.
- Create new Android upload keystores (PRESSO's were deliberately not copied).
- Add `google-services.json` / `GoogleService-Info.plist` from the Pezvo Firebase project.
- Admin production API URL: `admin/src/environments/environment.prod.ts` (`https://api.pezvo.com`).
- Website: fill `website/.env.example` → `.env.local`.

## Content to review before launch

Seed data in the API still describes the PRESSO operation and should be confirmed for Pezvo:
service areas and store (`Infrastructure/Data/Configurations/StoreLocationConfiguration.cs`,
`AppConfigConfiguration.cs`), seeded testimonials (written for PRESSO, don't reuse as Pezvo
reviews), pricing/catalogue, and welcome offer (`appsettings.json → WelcomeOffer`). A few seeded
banner image URLs still load from PRESSO's blob storage. Re-upload them from the admin portal.
The support email `support@pezvo.com` and domain `pezvo.com` are placeholders.
