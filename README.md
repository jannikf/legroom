<h1 align="center">
  <img src="docs/images/boarding-pass.png" width="800" alt="Legroom — Your Mac deserves an exit row. A passenger in seat 29B hugs his knees.">
</h1>

<p align="center">
  <b>See what’s filling your Mac, and clear what you don’t need.</b><br>
  Native, fast, private. No account and no tracking, and your files stay on your Mac.
</p>

<p align="center">
  <img src="docs/images/overview.png" alt="Legroom's overview: free space, a bar showing what fills the disk, and the largest items">
</p>

## Why Legroom

- **It explains.** Not just “12 GB in `vm_bundles`”, but what it is, whether it can go, and what you’d lose.
- **It’s honest about gaps.** When macOS won’t let it read something, Legroom says how much is missing instead of leaving you guessing.
- **It’s careful.** Only things that rebuild themselves are deleted outright. Anything you might miss goes to the Bin. Photos, chats and Docker data are left alone, with directions for clearing them properly.
- **It’s quick.** Millions of files are measured in seconds, by the space they really take on disk.

<p align="center">
  <img src="docs/images/clear.png" alt="The Clear out page, with each item explained">
</p>

<p align="center">
  <img src="docs/images/tidy.png" alt="The Tidy up page, with suggested folders">
</p>

## What it does

- **Overview.** What fills the disk, what macOS hides, what it clears by itself, and what has grown since an earlier scan.
- **Clear out.** Caches, AI models, build files and more, each explained. Say how much room you need, and Legroom finds the least painful way there.
- **Tidy up.** Files that belong together get a folder, in Downloads, Documents or any other folder, however deep they are now. Apple Intelligence suggests a place for the rest. For a full reorganization, an AI service can plan it from the names alone, with your own OpenRouter key. Nothing moves until you accept, and you can put everything back.
- **Explore.** Every folder as a list or a map, with an explanation of the ones it knows.
- **Large and old files, duplicates and similar photos.** Collect what you don’t want from any page, then move it all to the Bin together. Your Photos library isn’t touched.
- **Apps.** Remove an app with its leftovers, and find what deleted apps left behind.
- **Developer.** Simulators one by one, the `node_modules` of old projects, and Docker’s images and build cache.
- **Menu bar.** Available space, what grew, and shortcuts to clearing and tidying, with a warning when space runs low. Legroom stays there when you close its window; turn it off in Settings.

The [menu bar passenger](docs/menu-bar.md) wears sunglasses when there’s plenty of room. Below 20% available, he loses the shades. Below 10% or your chosen warning limit, he squints and an exclamation mark appears.

## Install

Download the `.dmg` from the [latest release](https://github.com/jannikf/legroom/releases/latest), open it and drag Legroom to Applications. You need macOS 15 or later. You can also [build it from source](#building-from-source).

Published versions are signed and notarized, and keep themselves up to date. **Legroom → Check for Updates…** checks right away.

On first launch, turn on **Full Disk Access** (System Settings → Privacy & Security). Without it, macOS hides Photos, Messages, Mail and device backups, which are often the largest things on a Mac.

## Good to know

- **Available** is the same figure as in Finder: what’s free now, plus what macOS clears by itself when something needs the room. Legroom shows the two apart. The second part is often photos that are also in iCloud.
- Copies that share their data on disk are counted once, in the folder that comes first alphabetically. If one was changed afterwards, both count in full, as macOS doesn’t say how much they still share.
- Files that only exist in iCloud take no space, so they aren’t counted. Legroom never downloads them.
- Moving something to the Bin frees the space once you empty the Bin.
- Erasing a simulator, removing Docker images and deleting a snapshot can’t be undone. Legroom asks first.
- Tidying reads file names and first pages on your Mac, and groups files that share a name, like a company or a project. With macOS 26 and Apple Intelligence on, the rest is sorted by subject. Fonts, books and 3D models go by type, and so does anything it can’t place. It looks in all folders, however deep, except code and programs. Files in your own folders only move when their name matches a group, and whole folders can move too. Only identical copies and installers over a month old are suggested for the Bin.
- For smarter tidying, turn on OpenRouter in Settings and add your own key. An AI service then plans the folders from the names of everything in the folder, however deep, never the contents. Code and programs stay in one piece, and only move if you tick them. You see the names before each request and can leave any out. Legroom asks for services that keep nothing and don’t train on it. Your OpenRouter account may also allow some that keep requests to prevent abuse, until you choose “ZDR only” in its [privacy settings](https://openrouter.ai/settings/privacy). The key stays in your keychain. It’s off by default.
- Legroom keeps your last scan, folder sizes from earlier ones, and a list of what you cleared, on your Mac only. The last scan is there when you open Legroom, and with Full Disk Access on it’s measured again in the background when it’s over an hour old.

## Building from source

Requires macOS 15 or later and Swift 6 (Xcode or the Command Line Tools).

```bash
./build.sh            # builds Legroom.app in the project folder
./build.sh install    # builds, copies to /Applications and restarts Legroom
swift test            # tests the scanner, the catalogue and the cleaner
```

Local builds are marked as development builds, so the updater never replaces them on its own.

### Teaching Legroom something new

Everything it recognises is a rule in [`Catalogue.swift`](Sources/LegroomCore/Catalogue.swift): the folder, what it is, and what happens when it’s cleared. Tests make sure rules stay specific and never overlap.

### Releases

Write `docs/release-notes/<version>.md`, then **Actions → Release → Run workflow** with that version. The workflow signs Legroom with a Developer ID, notarizes it with Apple and publishes it as a GitHub Release. Installed copies find it within a day. The secrets it needs are listed at the top of `.github/workflows/release.yml`.

See [the plan](docs/plan.md) for what’s next.
