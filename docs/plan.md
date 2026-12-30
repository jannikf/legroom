# Plan

Legroom answers three questions: what’s filling my Mac, can it go, and what would I lose?

## Principles

1. **Explain before clearing.** Nothing can be cleared without saying what it is and what happens next.
2. **Delete only what comes back by itself.** Everything else goes to the Bin, or stays put with directions.
3. **Say what isn’t known.** Space that can’t be read is shown as its own amount.
4. **Nothing leaves the Mac unless you send it.** The only network traffic is the update check, and names of files for tidying if you turn on OpenRouter. It’s off by default, shows the names before each request, and never sends contents.

## 0.1: the foundation

- [x] Whole-disk scan by real size on disk, compared with what macOS reports
- [x] Overview, with unreadable space shown separately
- [x] Catalogue of known items, in three groups: comes back by itself, your call, better done elsewhere
- [x] Clearing, with checks right before every path is touched
- [x] Explore folders by size
- [x] Check for Updates, with the same mechanism as Finito and Blink
- [x] What has grown since an earlier scan, and a history of what was cleared
- [x] “I need 20 GB”: the least painful way to get there
- [x] A map of any folder, with explanations
- [x] A collector for things picked on any page; they only ever go to the Bin
- [x] Large and old files, duplicates, similar photos
- [x] Removing apps with their leftovers, and leftovers of deleted apps
- [x] Simulators one by one, `node_modules`, Docker’s images and build cache
- [x] Space macOS manages, and local snapshots
- [x] A menu bar panel, with a warning when space is running out
- [x] [Passenger menu bar icon](menu-bar.md) with three storage levels
- [x] The design of the menu bar panel
- [x] Tidy up: groups files that share a name, and Apple Intelligence suggests folders for the rest, with undo
- [ ] Tried on a real Mac, with and without Full Disk Access
- [x] First release published

## 0.2: tidying everything

- [x] Tidy up looks in every folder, moves whole folders, and makes subfolders in large ones
- [x] Optional planning through OpenRouter, from names only
- [x] The last scan is there when Legroom opens, and is measured again in the background
- [x] The same settings in the menu bar panel and on the Settings page

## Later

- Duplicate folders as one item, such as a download that’s also in a project
- Danish

## Not planned

- Malware scanning
- “Speed up your Mac”, memory cleaning or scare messages
- Clearing in the background without asking
- The Mac App Store, as its sandbox rules out scanning the whole disk
