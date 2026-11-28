# Vinile A1

Vinile A1 is an iPhone project for browsing a personal record collection through a 1970s-style jukebox. Its 3D cabinet, the **Banco**, shows two album sleeves side by side. Swipe a sleeve to browse, drag the cabinet to rotate it, or tap the selected cover to inspect the release.

## Run the development build

The app signs in to Discogs using OAuth and loads the account’s collection into the 3D Banco. The build can search the loaded collection and the Discogs catalog, read the wishlist, open release details and copy notes, and store listening links on this device. Adding releases and managing wishlist purchases remain in development.

1. Create a local file named `Discogs.env` in the project directory with `DISCOGS_CONSUMER_KEY=...` and `DISCOGS_CONSUMER_SECRET=...` from your registered Discogs application. Git excludes this file.
2. Open [VinileA1.xcodeproj](VinileA1.xcodeproj) in Xcode, select the **VinileA1** scheme and an iPhone simulator running iOS 17 or later.
3. Run the app and choose **Accedi con Discogs**. Sign in and authorize the registered app on Discogs.

The development build includes the application credentials in its bundle. Decide how to protect the consumer secret before distributing the app.

Press **⌘U** to run the [UI test](VinileA1UITests/BancoTests.swift). The test launches an isolated catalog fixture to exercise the existing Banco interactions.

## Roadmap

| Stage | What collectors can do |
| --- | --- |
| In development | Sign in with Discogs, browse collection copies in the 3D jukebox, search the catalog, read the wishlist, and open release details. |
| First release · Personal collection | Sign in with Discogs and sync the full collection, including copies outside custom folders. Browse by cover or jump to a specific pressing. Open its tracklist and copy notes directly from the cabinet. Manage the account, preferred music service, and dark appearance from the profile. |
| First release · Discovery and wishlist | Compare pressings in the Discogs catalog and add the chosen edition to the collection or wishlist. When buying a wanted pressing, record one copy and remove the wish. If removal fails, retry it without adding a second copy. |
| First release · Listening | Attach an Apple Music or Spotify album or playlist to a specific release. Keep that link when the record moves from the wishlist to the collection. |
| Later | Scan a barcode to find candidate pressings. Review suggested streaming matches when an album has several digital editions. |

Advanced copy editing, folder management, and browsing artist discographies or label catalogs are under consideration.

**iPhone Duo design study.** Two prototype flows explore switching displays. When browsing at home, opening the phone shows the tracklist beside the Banco. Closing it returns to the same selected copy. In a shop, opening the phone keeps search results beside the selected pressing. Closing it during a purchase keeps the pressing and destination folder ready for confirmation. The purchase is simulated. Release timing is open while we assess whether the tracklist helps collectors choose a record and test readability and one-handed use on the device.
