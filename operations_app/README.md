# pezvo_operations

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Logins (email + one-time code, no passwords)

Staff sign in with their email; the server emails a 6-digit code. Accounts
are created only by an admin in **Admin → Staff** (name, email, phone, role).

| Role | What they see | Local test account |
|---|---|---|
| Operator (solo, full cycle) | Every order: pickup → facility → delivery | `ops@pezvo.com` |
| Rider | Pickup and delivery jobs, door flow, cash collect | `rider@pezvo.com` |
| Facility staff | Intake, washing/ironing stages, ready for delivery | `facility@pezvo.com` |

Local test accounts use the fixed test code stored in the local database
(`AppConfigs` key `test_otp:<email>`, same code as the customer test login),
so no email is sent. They exist only in the local database, not on live.

**Local admin web (http://localhost:4300):** `admin@pezvo.com`, same test code.
The local email key can't send codes, so this test admin is the way in. It
must be on the admin list when the API starts; it is added through an
environment variable, not a file:

```
AdminAuth__AllowedEmails="<emails from appsettings.json>,admin@pezvo.com" \
CorsOrigins__3=http://localhost:4300 \
ASPNETCORE_ENVIRONMENT=Development ASPNETCORE_URLS=http://localhost:5181 \
./bin/Debug/net10.0/Pezvo.API
```

## Which API the app uses

Set in one place, `lib/core/config/api_env.dart`:

| How you run it | API |
|---|---|
| `flutter run` (debug) | Local API on this machine: `http://localhost:5181`, or `http://10.0.2.2:5181` on the Android emulator |
| `flutter build apk / appbundle / ipa / web` (release) | Live API `https://api.pezvo.in`, always. A local address passed at build time is ignored |
| Debug, switched to Live | Use the **API: Local** switch on the login screen (debug builds only) to switch to Live. It is remembered |
| Real phone in debug | `flutter run --dart-define=API_BASE_URL=http://<your laptop's Wi-Fi IP>:5181` |

