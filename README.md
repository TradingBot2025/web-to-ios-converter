# WebToiOS Converter


Turn any website into an installable iOS app for iPhone & iPad — full-screen, with an app icon.


**Live app:** `https://web-to-ios-converter.vercel.app`


## Download the ready-built .ipa (unsigned, sign it yourself)


**Direct download:** https://github.com/TradingBot2025/web-to-ios-converter/releases/download/v1.1.0/WebToiOS-Unsigned.ipa


Release page: https://github.com/TradingBot2025/web-to-ios-converter/releases/tag/v1.1.0 — `WebToiOS-Unsigned.ipa` (49.4 KB, sha256 `cd56ec475084a64425fc7827d74bd0e5cb2ee56c9702c37f66cd7ee9e9e0dc31`)


This is a complete native iOS app (full-screen WKWebView). It is **unsigned on purpose** — Apple only allows signing with YOUR Apple ID, so you sign it at install time, your way:


1. (Optional, before signing) Unzip the .ipa and edit `Payload/*.app/app-config.json` to set your app name, website URL and theme colour.
2. Sign & install with **AltStore / SideStore / Sideloadly** (your free Apple ID, 7-day signing, re-sign to keep using it) or **Xcode** (free Apple ID), or a paid Apple Developer certificate ($99/yr) for 1-year/TestFlight/App Store use.
3. The app then opens your URL full-screen on iPhone/iPad. No Android/APK — iOS only.


How it works
1. Paste your website URL, app name, Bundle ID and theme colour.
2. Click **Build my free iOS app**.
3. Download: `manifest.json` (PWA), `capacitor.config.json`, `Info.plist`, `BUILD_IOS.md`, `wrapper.html`.
4. `/api/build` (POST `{name,url,bundle}`) returns the same build plan as JSON. GET returns health.




## Install on iPhone & iPad — today, no signing
Open your site in **Safari → Share → Add to Home Screen**. Full-screen app icon, no certificate needed.




## Real signed .ipa
Apple signing must use **your own** Apple ID / developer account — no public website can mint your certificate (Apple rule).




- **Free (Mac/Xcode):** install Capacitor, `npx cap add ios`, open in Xcode, pick your free Apple ID under Signing & Capabilities (Xcode creates your free cert), Archive → Export .ipa.
- **Free (Windows):** build an unsigned .ipa with Capacitor/Xcode-on-Mac/CI, then sideload with AltStore/Sideloadly using your free Apple ID (7-day re-sign).
- **Paid ($99/yr Apple Developer):** add your certificate + provisioning profile, export a 1-year signed .ipa, or upload to TestFlight/App Store.
- **Ready-built:** download `WebToiOS-Unsigned.ipa` from the v1.1.0 Release above and sideload/sign it yourself as described there.




Exact commands are generated in the downloaded `BUILD_IOS.md` for your app name/URL/Bundle ID.




## Structure
- `index.html` — the whole web app (UI, preview, downloads). Served at `/` by Vercel (`vercel.json` rewrite).
- `api/build.ts` — plain-JS serverless build-plan API (no build step).
- `ios-app/` — native WKWebView app source (`project.yml` for XcodeGen, `Sources/AppDelegate.swift`, `Sources/app-config.json`, `Info.plist`). Built unsigned by `.github/workflows/build-ipa.yml` on a macOS runner and attached to GitHub Releases.
- `index.tsx` — legacy stub, unused.




## Optional server signing
Set `APPLE_TEAM_ID` (and your own cert/profile) in Vercel Environment Variables if you later connect a Mac/CI builder (e.g. Fastlane on a Mac runner). Vercel alone cannot compile/sign iOS binaries.
