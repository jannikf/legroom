# Plan

Legroom answers three questions: what’s filling my Mac, can it go, and what would I lose?

## Principles

1. **Explain before clearing.** Nothing can be cleared without saying what it is and what happens next.
2. **Delete only what comes back by itself.** Everything else goes to the Bin, or stays put with directions.
3. **Say what isn’t known.** Space that can’t be read is shown as its own amount.
4. **Nothing leaves the Mac.** The only network traffic is the update check.

## 0.1: the foundation

- [x] Whole-disk scan by real size on disk, compared with what macOS reports
- [x] Overview, with unreadable space shown separately
- [x] Catalogue of known items, in three groups: comes back by itself, your call, better done elsewhere
- [x] Clearing, with checks right before every path is touched
- [x] Explore folders by size
- [x] Check for Updates, with the same mechanism as Finito and Blink
- [ ] Tried on a real Mac, with and without Full Disk Access
- [ ] Release secrets added, first release published

## 0.2: closer to the source

- Simulators one by one, with when each was last used, erased through `simctl`
- Docker’s own breakdown of images, containers and volumes
- Large files and old downloads
- Duplicate folders, such as a download that’s also in a project

## Later

- What has grown since the last scan
- A menu bar item that warns when space is running out
- Danish

## Not planned

- “Speed up your Mac”, memory cleaning or scare messages
- Clearing in the background without asking
- The Mac App Store, as its sandbox rules out scanning the whole disk
