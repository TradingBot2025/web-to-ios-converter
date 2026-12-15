# WebToiOS Converter

Turn any website into an installable iOS/Android app — like FreeWebToApk, but for iPhone.

**Live app:** open the Vercel deployment for this repo (project `web-to-ios-converter`), e.g. `https://web-to-ios-converter.vercel.app`

## How it works
1. Paste your website URL, app name, Bundle ID and theme colour.
2. Click **Build my free iOS app**.
3. Download: `manifest.json` (PWA), `capacitor.config.json`, `Info.plist`, `BUILD_IOS.md`, `wrapper.html`.
4. `/api/build` (POST `{name,url,bundle}`) returns the same build plan as JSON. GET returns health.

## Install on iPhone — today, no signing
Open your site in **Safari → Share → Add to Home Screen**. Full-screen app icon, no certificate needed. Android: Chrome → Install app.

## Real signed .ipa
Apple signing must use **your own** Apple ID / developer account — no public website can mint your certificate (Apple rule).

- **Free (Mac/Xcode):** install Capacitor, `npx cap add ios`, open in Xcode, pick your free Apple ID under Signing & Capabilities (Xcode creates your free cert), Archive → Export .ipa.
- **Free (Windows):** build an unsigned .ipa with Capacitor/Xcode-on-Mac/CI, then sideload with AltStore/Sideloadly using your free Apple ID (7-day re-sign).
- **Paid ($99/yr Apple Developer):** add your certificate + provisioning profile, export a 1-year signed .ipa, or upload to TestFlight/App Store.

Exact commands are generated in the downloaded `BUILD_IOS.md` for your app name/URL/Bundle ID.

## Structure
- `index.html` — the whole web app (UI, preview, downloads). Served at `/` by Vercel (`vercel.json` rewrite).
- `api/build.ts` — plain-JS serverless build-plan API (no build step).
- `index.tsx` — legacy stub, unused.

## Optional server signing
Set `APPLE_TEAM_ID` (and your own cert/profile) in Vercel Environment Variables if you later connect a Mac/CI builder (e.g. Fastlane on a Mac runner). Vercel alone cannot compile/sign iOS binaries.
