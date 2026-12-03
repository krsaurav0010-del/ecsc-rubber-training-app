# Rubber Technology Training – Android app

The app contains 17 offline training modules (one combined file in `content/training.html`). It works without internet.

Phone design: `shell.html` (home, reader, search and certificate screens) and `reader.css` (phone reading layout applied inside each module). `prepare.py` combines them with the content into `www/index.html` during the build.

## How the APK is built
Every push to `main` runs the **Build Android APK** workflow (Actions tab). After about 5–10 minutes:
- **Releases** (right-hand side of the repository page) has a new release with the APK, the easiest way to download it on a phone; or
- **Actions → the latest run → Artifacts** has the same APK in a zip.

To build again without changes: Actions → Build Android APK → Run workflow.

## Signing (needed so new versions install over old ones)
Add these repository secrets (Settings → Secrets and variables → Actions):
`APP_KEYSTORE_B64` (the keystore file, base64), `APP_STORE_PASSWORD`, `APP_KEY_PASSWORD`, `APP_KEY_ALIAS`.
Without them the workflow builds a debug APK: it installs, but each build has a different key, so the old app must be uninstalled before installing a new build (progress is then lost).
Never commit the keystore to this repository if it is public.

## Updating the content
Replace `content/training.html` with the new combined file and push. A new APK is built automatically.

## Installing on a phone
1. Download the APK on the phone (from Releases, or receive it by WhatsApp, email or Drive).
2. Tap it. If asked, allow installs from that app (Files, Chrome or WhatsApp).
3. Tap **Install**. If Google Play Protect warns about an unknown developer, choose **Install anyway**.

## Notes
- **Print / PDF** and the certificate buttons open Android's print screen; choose **Save as PDF**.
- iPhone: an iOS version needs a Mac with Xcode and an Apple Developer account (`npx cap add ios`).
