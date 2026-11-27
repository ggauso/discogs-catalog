# Vinile A1

Vinile A1 is an iPhone project for browsing a personal record collection through a 1970s-style jukebox. Its 3D cabinet, the **Banco**, shows two album sleeves side by side. Swipe a sleeve to browse, drag the cabinet to rotate it, or tap the selected cover to inspect the release.

## Try the prototype

The SwiftUI app renders the Banco in SceneKit and opens with a bundled catalog of 300 sample releases. You can search by artist, title, or catalog number, pick a record at random, and open its release page on Discogs. The interface is in Italian. You can run it without a Discogs account or API credentials.

1. Open [VinileA1.xcodeproj](VinileA1.xcodeproj) in Xcode on macOS.
2. Select the **VinileA1** scheme and an iPhone simulator running iOS 17 or later.
3. Press **⌘R** to run. Start with *Blue Lights (Volume 1)* and swipe the sleeve to see *The African Beat*. Tap **Cerca** to jump to a release elsewhere in the catalog.

Press **⌘U** to run the [UI test](VinileA1UITests/BancoTests.swift) on the selected simulator. The project has been tested with Xcode 26.1.1 on an iPhone 17 simulator running iOS 26.1.
