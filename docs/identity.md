# Seat 29B

![Legroom — Your Mac deserves an exit row.](images/boarding-pass.png)

The Bear Hug passenger in 29B has just discovered that the seat in front reclines. His knees are tucked under his chin. His expression says he expected this.

Use the [square badge](../Resources/LegroomLogo.png) for the app and avatars. Keep the yellow around the passenger. The [boarding pass](images/boarding-pass.png) pairs the badge with the name for wider spaces. At widths below 400 points, use the badge beside a plain text title.

## Colour and type

| Colour | sRGB | Use |
| --- | --- | --- |
| Marigold | #F5B833 | Badge background and seat label |
| Ink | #063026 | Hair, trousers, wordmark and ticket stub |
| Pine | #176B4F | Cabin interiors |
| Cream | #FFF7DB | Passenger and ticket paper |

Use the Mac system font in Black for the wordmark and Medium for the tagline. Set the seat number in bold system monospace. Keep the app’s usual system text styles and adaptive colours for controls and file sizes.

## Voice

Let the passenger take the joke. Keep it dry and brief. A launch headline could read “Somebody just reclined into your Downloads folder.” Follow it with what Legroom does in plain language.

When someone is deciding what to clear, name the files, explain the consequences and say what can be recovered. Keep jokes out of permissions, confirmations and errors.

## Artwork

[LegroomLogo.swift](../Sources/Legroom/LegroomLogo.swift) draws the passenger at each size. Below 48 drawing units the badge drops the knee highlights and swept fringe and gives the eyes and mouth heavier strokes. The Dock icon adds a 10% inset on each side.

To regenerate the badge, app icon and boarding pass from the repository root on macOS, run

```sh
mkdir -p .build
swiftc Sources/Legroom/LegroomLogo.swift scripts/make-icon.swift -o .build/make-icon
.build/make-icon
```

## Disk image

The window people see when they open the download uses the cabin's sky, with the plane flying from Legroom to the Applications folder. [make-dmg-background.swift](../scripts/make-dmg-background.swift) draws the picture and [make-dmg-layout.py](../scripts/make-dmg-layout.py) places the icons. Each starts with how to run it. The results are saved in `Resources/DiskImage`, so `scripts/release.sh` needs nothing extra.

## In the cabin

[Cabin.swift](../Sources/Legroom/Cabin.swift) draws the scenes in SwiftUI. On Overview, the passenger puts on sunglasses and stretches his feet into the next window when at least 20% of the disk is available, counting what macOS clears when needed. Below that he gets the marigold seat from the app icon. This cutoff only changes the illustration and caption. The numbers always come from the scan.

A suitcase on a peach banner marks scanning and Clear out. A folder on a mint banner marks Explore, Tidy up, Similar photos and History. Settings has a gear on a lavender banner. The other pages have the suitcase. Narrow windows drop the plane and its flight path first.

To preview the two Overview poses with fictional files, run these commands after building the app.

```sh
Legroom.app/Contents/MacOS/Legroom -LegroomDemo YES -LegroomPage overview -LegroomSnapshot .build/roomy.png
Legroom.app/Contents/MacOS/Legroom -LegroomDemo YES -LegroomPage overview -LegroomSnapshot .build/cramped.png -LegroomCramped YES -LegroomCompact YES -LegroomDark YES
```

Other demo pages include `welcome`, `scanning`, `clear`, `explore` and `tidy` (add `-LegroomTidied YES` for suggestions).

## Navigation layout

All results pages share one fixed banner above their scrolling content. The top bar has six sections; Files and More hold several pages each, with a picker under the banner. Narrow windows show icons with tooltips to keep all six tabs in place. Keep the dimensions in `ResultsLayout` and put new results pages inside the same container. Changing tabs should preserve the selected folder and each page’s scroll position. Opening a different folder intentionally starts its list at the top.

Run `swift test` to check [navigation geometry](../Tests/LegroomLayoutTests/NavigationTests.swift) with demo data. The tests measure the actual SwiftUI frames in an offscreen window. If a shared dimension changes intentionally, check all pages at the minimum window size before updating the expected measurements.
