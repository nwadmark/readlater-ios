# ReadLater for iPhone

Save a link from the Share sheet, pin what you want to read next and return to a short reading list. The iOS 17+ app starts in a private device library. Sign in with Google after configuring sync to see the same account library as the website.

## Run it in Xcode

1. Open **ReadLater.xcodeproj** on a Mac with Xcode 16 or newer. Allow Swift Package Manager to resolve GoogleSignIn from the official Google repository.
2. Choose the **ReadLater** scheme, select an iPhone simulator and run. Guest mode needs no API, login or secrets. The native library starts empty.
3. For an iPhone, copy Local.example.xcconfig to **Local.xcconfig** beside Config.xcconfig. Set DEVELOPMENT_TEAM and APP_ID. Remove the three example Google and host lines until they are configured. Select your signing team for both targets. Register the main ID, its .Share extension and the group named group.<APP_ID> in your Apple Developer account. Enable the same App Group for both targets. Xcode uses automatic signing. If you change the bundle ID, register that exact ID in Google too.
4. In Safari, tap Share → More → Edit and add ReadLater. Sharing one URL or a piece of text with a URL writes one protected capture file. Open the app to import and sync. URLs shared before the first launch go to the device library.

To compile without a signing team, run the following on macOS.

```sh
xcodebuild -project ReadLater.xcodeproj -scheme ReadLater -configuration Debug \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

The Cloud SwiftUI preview uses the app's views and a temporary sample library. Reload resets its contents. Safari, Share, storage, metadata, sign-in and sync require the native app.

## Connect the existing library

The website only exposes Next.js server actions. See [the source review](WEB.md) for ownership, API and schema details. The mobile API is an independent Node deployment. It uses the web tables directly with parameterized SQL. No web repository changes, schema push, migrations or NextAuth secrets are needed.

1. In the same Google Cloud project as the web sign-in, create an **iOS** OAuth client for the app bundle ID. Add your Google account as a test user if the consent screen is in testing. This flow uses the iOS client as the audience. Use its public client ID for both settings below. There is no web client secret in the app.
2. Create a **separate** Vercel project from this repository. Set Root Directory to **service**, Framework Preset to **Other**, Node to 22 or 24 and use the default install step. The function is service/api/library.js. No frontend build is needed. Set these values in the hosting provider’s protected environment settings before deployment.

   | Service setting | Value |
   | --- | --- |
   | DATABASE_URL | TLS connection string for the ReadLater Neon database. Use a separate role with public schema usage, select and insert on User and Account, and select, insert, update and delete on Link. Prefer a Neon test branch for the first check. |
   | GOOGLE_IOS_CLIENT_ID | The exact iOS client ID, ending in .apps.googleusercontent.com |

3. Deploy that project. A GET to **https://your-host/api/library** without credentials should return HTTP 401 and JSON. If the hosting platform presents a login page, the iPhone cannot reach the API. Use a production API domain that accepts requests and let the handler authenticate each call.
4. In ignored Local.xcconfig set GOOGLE_CLIENT_ID, REVERSED_CLIENT_ID (the Google URL scheme) and SYNC_HOST (hostname only, with no scheme, path or slash). Rebuild. Open the account button and sign in. A first login with a new verified Google subject creates User and Account together. An email collision with a different subject fails closed.
5. To confirm sync, use a test Google account. Save a distinct link on the website, pull down on the iPhone, change its title and status, and reload the site. Save another link from Safari and reopen ReadLater. Confirm it appears once on both clients. Delete only that test link and verify the result after refresh.

### Service checks

```sh
cd service
npm ci
npm test
npm start
```

Node 22+ serves the API on 127.0.0.1:3100 for local HTTP checks. Set environment variables through your shell's secret manager for authenticated use. Tests run offline against disposable PGlite tables and need no credentials. GitHub Actions runs these tests and an unsigned iOS Simulator build.

## How changes travel

- **Capture** uses an App Group inbox. The extension never needs an OAuth token or a network response. Files are routed to the active library at capture time. If you switch accounts, return to the original one to import pending files.
- **Reading** uses Safari's reader mode when available. Opening a To Read item advances it to In Progress. Hold a link for shortcuts. Pinning and grid preference are local to each library. Search covers title and URL.
- **Offline** keeps the library, statuses and queued changes in an atomically written, protected file per account. Original article pages still require network access. Link Presentation fetches missing titles on the device. A failed fetch leaves the source visible. Google’s SDK manages credentials. Signing out returns to guest mode, retaining the account cache for the next sign-in.
- **Sync** sends an ID token as a bearer credential to GET or POST /api/library. The service checks Google's signature, expiry and audience, resolves the account by provider subject and serializes changes per subject inside a transaction. POST accepts one create, status, title, metadata or delete change. GET returns the current library, with creation times in Unix seconds. The app flushes pending edits before replacing its snapshot. It retries on foreground, connectivity return or manual refresh. Same-field edits use arrival order. Deletions win over later title/status updates. If an offline save duplicates a URL already online, the server copy wins and edits to the duplicate are discarded.
- **Privacy** keeps device links separate until you choose to copy them. A guest browser cookie cannot identify the iPhone. Pins do not upload. No background push or live web invalidation is installed. Refresh each client to see remote changes.

## Device checks before distribution

Check Safari and text sharing in airplane mode, relaunch with pending edits, reconnect, and verify one copy per save. Check two Google accounts and sign out between them. Exercise VoiceOver, large type, dark mode, title editing, delete confirmation and broken metadata URLs. Use a physical device to validate signing, callback schemes and protected App Group storage.
