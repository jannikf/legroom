# Menu bar

The icon and the panel under it work, but look plain on purpose: the design is still to be made.
Follow [identity.md](identity.md).

## What to design

Everything is in `Sources/Legroom/MenuBar.swift`, below `// MARK: - Appearance`.

- **`MenuBarLabel`**, the icon. Three states: normal, scanning, and space running low. Normal is the
  passenger in one colour (`LegroomLogo.menuBar`), a first version; the other two are still plain symbols. macOS draws it in
  one colour, about 18 pt high, on light and dark menu bars, so the states have to differ in shape.
  Use a template image. The available space can stand beside it (off by default).
- **`MenuBarPanel`**, the panel, 320 pt wide now. It can be laid out in any way.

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
