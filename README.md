# Rubber technology learning app (no-server version)

Android app (Flutter). No backend: phones are unlocked with signed codes.

| Where | What |
| --- | --- |
| `app/` | The app: Learn (18 modules), Q&A Bank, Practice, My account |
| `app/android_overrides/MainActivity.kt` | Screenshot block, Phone ID, root/emulator check, signing check |
| `.github/workflows/` | 1 - Generate signing key (once), 2 - Build Android app (runs on every push to `academy-app`) |
| branch `academy-data` | `config.json` (settings) and `packs/` (encrypted content) that phones download |

## How access works

1. The app shows a **Phone ID**. The customer pays by UPI and sends name, Phone ID and UTR on WhatsApp.
2. You make an **unlock code** in the private admin tool (`academy-admin-tool.html`, kept off GitHub).
   The code is signed with your secret key, works only on that Phone ID, and has an end date.
3. The customer pastes the code; the app checks the signature and opens the encrypted course built into the app (`app/assets/pack.bin`).

The app must reach `config.json` at least every `offlineDays` days. Phone IDs listed in `revoked`
are switched off at their next check.

## Everyday tasks

- **Change price, UPI, QR, notice:** admin tool > App settings > Make config.json, then paste it into
  `config.json` on the `academy-data` branch.
- **Update content:** the course ships inside the app. To change it, build a new `pack.bin` (admin tool > Content),
  replace `app/assets/pack.bin`, raise `bundledPackVersion` in `app/lib/core/license.dart`, and rebuild. (Optional: an
  over-the-air update can still be published with Content version and Content pack link in App settings.)
- **New app version:** push to `academy-app` (or run workflow 2). Put the new build number in
  `latestBuild` and the release link in `apkUrl`.

## Before selling

1. Run workflow *1 - Generate signing key*, keep `upload.jks` offline, and add the secrets
   `KEYSTORE_BASE64` and `KEYSTORE_PASSWORD`. Rebuild.
2. Paste the build's certificate SHA-256 into Allowed signing certificates, so modified copies stop working.

Never commit the admin tool, the course content file or the signing key.
