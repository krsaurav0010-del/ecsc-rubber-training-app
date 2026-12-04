# Rubber technology learning app

Android app + Firebase backend + admin website.

| Folder | What it is |
| --- | --- |
| `app/` | Flutter Android app: OTP sign-in, UPI payment, one-phone lock, encrypted content, Learn / Q&A Bank / Practice / Me |
| `app/android_overrides/MainActivity.kt` | Screenshot block, hardware device key, root/emulator check |
| `functions/` | Cloud Functions: `registerDevice`, `requestMove`, `getNonce`, `getAccess`, `publishPack` |
| `firestore.rules`, `storage.rules` | Who may read and write what |
| `admin/src/admin.js` | Admin panel source (built into `site/admin/app.js` with `npm run build` in `admin/`) |
| `site/` | Website: `/` download page, `/admin/` admin panel |
| `.github/workflows/` | 1 - Generate signing key (once), 2 - Build Android app (runs on every push to `academy-app`) |

**Course content is not in this repository.** The modules, Q&A bank and practice questions are kept in a
separate file (`academy-content.json`) that you import in Admin > Content > Import JSON. It is then
published to phones only as an encrypted pack. Never commit it, the signing key, the PACK_KEY or
service-account files.

## Go live

1. **Firebase project** (console.firebase.google.com): create a project on the Blaze plan. Turn on
   Authentication (Phone, Email/Password), Firestore (region asia-south1) and Storage.
2. **Android app in Firebase**: add an Android app with package `com.elastomeracademy.elastomer_academy`.
   Add the SHA-256 printed by the build (step 5) to it, so phone OTP works.
3. **Repository secrets** (GitHub > Settings > Secrets and variables > Actions):
   `FB_API_KEY`, `FB_APP_ID`, `FB_SENDER_ID`, `FB_PROJECT_ID`, `FB_BUCKET` (from the Firebase Android app
   settings), and `KEYSTORE_PASSWORD`.
4. **Signing key**: run workflow *1 - Generate signing key* once, download the artifact, keep `upload.jks`
   safe offline, and save its base64 text as the secret `KEYSTORE_BASE64`.
5. **Build**: run workflow *2 - Build Android app* (or push to `academy-app`). The APK appears under
   Releases and as a run artifact; the run summary shows the certificate SHA-256.
6. **Backend** (on a computer with Node 22): `npm i -g firebase-tools`, `firebase login`, put your project
   id in `.firebaserc` and the web config in `site/admin/config.js`, then
   `firebase functions:secrets:set PACK_KEY` (paste `openssl rand -base64 32`),
   `cd admin && npm install && npm run build && cd ..`, `cd functions && npm install && cd ..`,
   `firebase deploy`.
7. **Admin user**: create an Email/Password user in Firebase Authentication, then create the Firestore
   document `admins/<that user's UID>` (any field).
8. **Settings and content**: open `https://<project>.web.app/admin`, sign in, fill App settings (price,
   UPI ID, QR image, certificate SHA-256), import `academy-content.json`, then Publish.
9. **Release**: upload the APK in App settings (sets the download link), share the download page.
