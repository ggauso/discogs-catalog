# Vinile A1

Vinile A1 is an iPhone project for browsing a personal record collection through a choice of 3D jukeboxes. **Banco A1**, **Console**, and **Sintonico** each show two album sleeves side by side. Choose a cabinet in **Profile → Collection view**. The app saves the choice on this device for each Discogs account. The **Shelf** view lets you browse a row of covers with the selected sleeve centered. In a jukebox, swipe a sleeve to browse, drag the cabinet to rotate it, or tap the selected cover to inspect the release.

## Run the development build

The app signs in to Discogs using OAuth and loads the account’s collection into the 3D Banco. The build can search the loaded collection from the Banco and search the Discogs catalog from navigation, read the wishlist, open release details and copy notes, remove an individual collection copy or a wishlist edition after confirmation, and store listening links on this device. Profile includes account information, a per-account music-service preference and a device-wide appearance choice. Catalog search and version comparison support adding a copy or wish. Copy additions have been checked with a real account; account switching, wishlist writes, removals and uncertain outcomes need further real-service verification. Wishlist purchases remain unimplemented.

1. Create a local file named `Discogs.env` in the project directory with `DISCOGS_CONSUMER_KEY=...` and `DISCOGS_CONSUMER_SECRET=...` from your registered Discogs application. Git excludes this file.
2. Open [VinileA1.xcodeproj](VinileA1.xcodeproj) in Xcode, select the **VinileA1** scheme and an iPhone simulator running iOS 17 or later.
3. Run the app and choose **Sign in with Discogs** (or **Accedi con Discogs** in Italian). Sign in and authorize the registered app on Discogs.

For simulator builds, leave code signing enabled. Disabling signing can prevent the simulator Keychain from saving the Discogs session after authorization. The development build includes the application credentials in its bundle. Decide how to protect the consumer secret before distributing the app.

Press **⌘U** to run the [UI test](VinileA1UITests/BancoTests.swift). The test launches an isolated catalog fixture to exercise the existing Banco interactions.

## Roadmap

| Stage | Current state | Remaining work |
| --- | --- | --- |
| Language | Italian and English are available. The app follows the device language by default, falls back to English for unsupported languages, and lets you choose in Profile. | Verify the complete flow with a real account and VoiceOver. |
| Discogs account and collection | OAuth sign-in, session restoration, collection browsing and release details are implemented. A real account with 43 copies has been exercised. Offline restoration and revoked sessions were tested with simulated responses. | Verify account switching, private collections, interrupted multi-page sync, real-service error recovery and credential protection before release. |
| Jukebox and copy details | The 3D Banco displays Discogs copies; local search, tracklists and copy notes are available. Automated browsing tests passed on iPhone 17 and Duo simulators. | Verify accessibility and the Duo-specific layout on physical devices and with a real account. |
| Discovery and wishlist | Catalog search and version comparison support pagination; copy and wishlist additions and removals are implemented. Two copies were added and found in the Banco with a real account; wish additions and removals were tested with simulated data. | Verify wish additions and uncertain outcomes with real services, complete the visual review, and implement recovery from interrupted wishlist purchases. |
| Listening | Manual Apple Music and Spotify links can be stored locally by account and release; Profile stores a preferred service per account. | Verify the complete link flow, account isolation and continuity after a wishlist purchase. |
| Appearance and later features | Light and dark appearances can be selected in Profile and the choice persists on the device. | Complete the visual and accessibility review; add barcode scanning and streaming suggestions; assess advanced copy editing and browsing. |

Advanced copy editing, folder management, and browsing artist discographies or label catalogs are under consideration.

**iPhone Duo.** The app adapts the Banco, release details, search and wishlist to the open display and keeps navigation on the right edge in both display configurations. Simulator checks cover selection and display changes. With a real Discogs session, a selected search result remained open when the Duo closed, and the return action preserved the query. The Figma study includes purchase and recovery flows that have not yet been implemented. The open display uses equal physical halves for the collection, search, and wishlist, with the navigation bar inside the right half. The Discogs catalog remains available from navigation, and collection search is available from the Banco on both displays. At certain zoom levels in Device Hub 27.2, clicks near the right edge did not reach even the system tab bar. Readability and one-handed use still need testing on a physical device.
