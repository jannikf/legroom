# Menu bar

The Passenger icon uses the [Bear Hug](identity.md) face in a fixed 27 × 18 point template. The expression and indicator both change so the same artwork works on light and dark menu bars.

![High, medium and low space in light and dark menu bars](images/menu-study/status.png)

[PassengerStatus.swift](../Sources/Legroom/PassengerStatus.swift) uses the available capacity reported by macOS, including purgeable space. The warning limit takes priority over the percentage.

| Available space | Passenger |
| --- | --- |
| 20% or more | Sunglasses and three bars |
| 10% to under 20% | Straight face and two bars |
| Under 10% or below the warning limit in Settings | Squint, frown and an exclamation mark |
| No reading | Straight face and a dash |

The passenger keeps showing capacity during a scan. Open the panel for progress or turn on the optional amount beside the icon in Settings. The notification threshold is set separately in GB.

## Panel

The panel is 320 points wide. Its views are in [MenuBar.swift](../Sources/Legroom/MenuBar.swift).

| Part | When it's shown |
| --- | --- |
| Available space, with a bar for used, cleared when needed, and free | Always |
| Space is running low | Below the limit chosen in Settings |
| Scan: not scanned yet or last scan, progress with Cancel, or time of the scan | Always, one of the three |
| What grew, up to three folders. Opens Overview | After a scan, when something grew |
| Clear out, with the size of what comes back by itself | After a scan, when there is any |
| Tidy Downloads, with the number of loose files. Starts the suggestions | Always; the number once Legroom may look |
| Open Legroom, Settings, Check for Updates, Quit | Always |

## What has to stay

- `MenuBarStatus`, `refreshMenuBar` and `tidyDownloads` decide what's shown and done. The views only draw it.
- Nothing is cleared or moved from the panel. Those buttons open the page where it's reviewed first.
- Say "available", the figure Finder shows, and never only "free".
- Keyboard and VoiceOver reach every button, in light and dark mode.
- No jokes about running low, errors or permissions.

## Seeing it

After `./build.sh`, with made-up data:

```sh
Legroom.app/Contents/MacOS/Legroom -LegroomDemo YES -LegroomPage menubar -LegroomSnapshot panel.png
```

Add `-LegroomMenu scanning` or `-LegroomMenu unscanned` for those states,
`-LegroomCramped YES -warnBelowGB 100` for low space, and `-LegroomDark YES` for dark mode.
