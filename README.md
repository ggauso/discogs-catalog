# Vinile A1

Vinile A1 is an iPhone project for browsing a personal record collection through a 1970s-style jukebox. Its 3D cabinet, the **Banco**, shows two album sleeves side by side. Swipe a sleeve to browse, drag the cabinet to rotate it, or tap the selected cover to inspect the release.

## Run the development build

The app signs in to Discogs using OAuth and loads the account’s collection into the 3D Banco. The build can search the loaded collection and the Discogs catalog, read the wishlist, open release details and copy notes, and store listening links on this device. Adding releases and managing wishlist purchases remain in development.

1. Create a local file named `Discogs.env` in the project directory with `DISCOGS_CONSUMER_KEY=...` and `DISCOGS_CONSUMER_SECRET=...` from your registered Discogs application. Git excludes this file.
2. Open [VinileA1.xcodeproj](VinileA1.xcodeproj) in Xcode, select the **VinileA1** scheme and an iPhone simulator running iOS 17 or later.
3. Run the app and choose **Sign in with Discogs** (or **Accedi con Discogs** in Italian). Sign in and authorize the registered app on Discogs.

The development build includes the application credentials in its bundle. Decide how to protect the consumer secret before distributing the app.

Press **⌘U** to run the [UI test](VinileA1UITests/BancoTests.swift). The test launches an isolated catalog fixture to exercise the existing Banco interactions.

## Roadmap

| Stage | Current state | Remaining work |
| --- | --- | --- |
| Language | Italian and English are available. The app follows the device language by default, falls back to English for unsupported languages, and lets you choose in Profile. | Verify the complete flow with a real account and VoiceOver. |
| Discogs account and collection | OAuth sign-in, session restoration, collection browsing and release details are implemented. A real account with 41 copies has been exercised. | Verify account switching, private collections, interrupted multi-page sync, error recovery and credential protection before release. |
| Jukebox and copy details | The 3D Banco displays Discogs copies; local search, tracklists and copy notes are available. Automated browsing tests passed on iPhone 17 and Duo simulators. | Verify two copies of one release with different notes, missing images, long titles, accessibility and the Duo-specific layout. |
| Discovery and wishlist | Initial Discogs catalog search and paginated wishlist reading are implemented; the wishlist has been viewed with a real account. | Verify catalog search with real data, compare pressings, add records and wishes, and recover safely from interrupted purchases. |
| Listening | Manual Apple Music and Spotify links can be stored locally by account and release. | Verify the complete link flow, account isolation and continuity after a wishlist purchase; add a preferred service. |
| Appearance and later features | Light appearance is in use. | Add dark appearance, barcode scanning and streaming suggestions; assess advanced copy editing and browsing. |

Advanced copy editing, folder management, and browsing artist discographies or label catalogs are under consideration.

**iPhone Duo design study.** The desktop Figma file contains flows for switching displays. When browsing at home, opening the phone shows the tracklist beside the Banco. Closing it returns to the same selected copy. In a shop, opening the phone keeps search results beside the selected pressing. Closing it during a purchase keeps the pressing and destination folder ready for confirmation. The purchase is simulated. Release timing is open while we assess whether the tracklist helps collectors choose a record and test readability and one-handed use on the device.
