# Vinile A1

Vinile A1 is an iPhone app for browsing a personal record collection. In **Profile → Collection view**, choose one of three 3D jukeboxes (**Banco A1**, **Console**, or **Sintonico**) or browse covers on the **Shelf**. Drag across the spines to move through the collection, then tap a spine to rotate nearby sleeves into view. Tap the selected sleeve to see that copy’s edition, tracklist, prices, and listening links. The app saves the view on this device for each Discogs account. On classic iPhones the app stays in portrait.

## Run the development build

The app signs in to Discogs using OAuth and loads the account’s collection. The build can search the loaded collection from any collection view and search the Discogs catalog from navigation, read the wishlist, open release details and copy notes, remove an individual collection copy or a wishlist edition after confirmation, and store listening links on this device. Profile includes account information, a per-account music-service preference and a device-wide appearance choice. Catalog search and version comparison support adding a copy or wish. Copy additions have been checked with a real account; account switching, wishlist writes, removals and uncertain outcomes need further real-service verification. Wishlist purchases remain unimplemented.

1. Create a local file named `Discogs.env` in the project directory with `DISCOGS_CONSUMER_KEY=...` and `DISCOGS_CONSUMER_SECRET=...` from your registered Discogs application. Git excludes this file.
2. Open [VinileA1.xcodeproj](VinileA1.xcodeproj) in Xcode, select the **VinileA1** scheme and an iPhone simulator running iOS 17 or later.
3. Run the app and choose **Sign in with Discogs** (or **Accedi con Discogs** in Italian). Sign in and authorize the registered app on Discogs.

For simulator builds, leave code signing enabled. Disabling signing can prevent the simulator Keychain from saving the Discogs session after authorization. The development build includes the application credentials in its bundle. Decide how to protect the consumer secret before distributing the app.

Press **⌘U** to run the [UI tests](VinileA1UITests/BancoTests.swift). The tests use isolated catalog fixtures for browsing, edition prices, and linking an album from Spotify search.

## Spotify search

For in-app album search, set `SPOTIFY_CLIENT_ID` in the local `Discogs.env` file. In the Spotify developer dashboard, enable iOS and Web API for the app and register `it.vinilea1.spotify://callback/spotify` with bundle identifier `it.vinilea1.banco.prototipo`. Search uses OAuth with PKCE and a public client ID. Development-mode users must be authorized in Spotify's dashboard. With no client ID, the listening form opens a prefilled search in Spotify and accepts a shared album or playlist link.

## Roadmap

| Stage | Current state | Remaining work |
| --- | --- | --- |
| Language | Italian and English are available. The app follows the device language by default, falls back to English for unsupported languages, and lets you choose in Profile. | Verify the complete flow with a real account and VoiceOver. |
| Discogs account and collection | OAuth sign-in, session restoration, collection browsing and release details are implemented. A real account with 43 copies has been exercised. Offline restoration and revoked sessions were tested with simulated responses. | Verify account switching, private collections, interrupted multi-page sync, real-service error recovery and credential protection before release. |
| Collection view and copy details | The profile offers three interactive 3D cabinets and a cover shelf with direct access to edition details. All views share the collection selection, search, tracklists, copy notes, and listening links. | Verify the new views on physical devices with VoiceOver and a live Discogs account. |
| Discovery and wishlist | Catalog search and version comparison support pagination; copy and wishlist additions and removals are implemented. Two copies were added and found in the Banco with a real account; wish additions and removals were tested with simulated data. | Verify wish additions and uncertain outcomes with real services, complete the visual review, and implement recovery from interrupted wishlist purchases. |
| Listening | Apple Music and Spotify links are stored by account and release. A configured Spotify search lets the user compare tracklists and approve an album before saving. | Verify Spotify authorization and linking with a live account, account isolation and continuity after a wishlist purchase. |
| Discogs values | Profile shows the collection estimate. Edition details show the lowest active asking price, a suggested price by media condition when available, and a link to sales history. | Verify the pricing endpoints with live accounts and confirm Discogs data terms before distribution. |
| Appearance and later features | Light and dark appearances can be selected in Profile and the choice persists on the device. | Complete the visual and accessibility review; add barcode scanning and streaming suggestions; assess advanced copy editing and browsing. |

Advanced copy editing, folder management, and browsing artist discographies or label catalogs are under consideration.

**iPhone Duo.** The app adapts the Banco, release details, search and wishlist to the open display and keeps navigation on the right edge in both display configurations. Simulator checks cover selection and display changes. With a real Discogs session, a selected search result remained open when the Duo closed, and the return action preserved the query. The Figma study includes purchase and recovery flows that have not yet been implemented. On the open display, collection, search, and wishlist use equal halves. The panels stack in portrait and sit side by side in landscape. The navigation bar stays on the right edge of the detail panel. The Discogs catalog remains available from navigation, and collection search is available from the Banco on both displays. At certain zoom levels in Device Hub 27.2, clicks near the right edge did not reach even the system tab bar. Readability and one-handed use still need testing on a physical device.
