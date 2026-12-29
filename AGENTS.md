# Legroom

A Mac app that shows what fills the disk and helps clear it. Read `docs/plan.md` first.

- `Sources/LegroomCore` measures, explains and clears, without any interface. `Sources/Legroom` is the app.
- Anything that deletes goes through `Cleaner`, and every change to it needs a test. Never loosen its checks to make something work.
- Moving files goes through `Tidier`, with the same care: never overwrite, and always leave a record that undoes it. Any AI only picks folders; it never suggests removing anything.
- `FolderPlanner` is the only thing that sends anything about files: names, after the user has seen them, and only with OpenRouter turned on. Never contents, and never without asking.
- A new `.delete` rule has to be something that comes back by itself. When unsure, use `.bin` or `.manual`.
- The text in a rule is a promise to the user: check that it's true.
- `Updater.swift` follows Finito's (`FinitoMac/App/Updater.swift`). Carry fixes across.
- Screenshots come from made-up data, never a real disk:
  `Legroom.app/Contents/MacOS/Legroom -LegroomDemo YES -LegroomPage overview -LegroomSnapshot file.png`
- Run `swift test` and `./build.sh` before pushing. Work on a branch, with a pull request into `main`.
- Release notes are written by hand in `docs/release-notes/`, for the people using the app.
- Ask before publishing a release.
