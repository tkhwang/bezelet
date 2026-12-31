# Bezelet

Your folders, one hover away at the edge of your Mac screen.

An index tape with the folder's name sticks to one side of the screen. Move the pointer to it and an island slides out with your Downloads, newest first. Move away and it hides again.

- **Any side**: drag the tape along its edge or to another one: top, bottom, left or right, on every display
- **Any folder**: Downloads to begin with; pick another under **Explorer** in the settings, or keep several as tabs
- **Drag out** to any app, or **drag in** to move a file to the folder (hold Option to copy). Existing files are never replaced.
- **Double-click** to open, **Space** for Quick Look, right-click to copy, copy the path, show in Finder or move to the Trash
- **⌃⌥B** opens it from the keyboard, ready to search

Position, folders and the rest are set from the gear in the island, a right-click on the tape, or the menu bar icon.

## Build and run

Needs macOS 14 or later and the Xcode Command Line Tools with Swift 6.0 or later; Xcode itself is not needed.

Build the app and open it:

```sh
./scripts/build-app.sh
open dist/Bezelet.app
```

After a rebuild, quit the running Bezelet from the menu bar icon first; otherwise `open` keeps the old one.

macOS asks once for access to the Downloads folder.

For development:

```sh
swift build         # debug build
swift run Bezelet   # build and run without the app bundle, Ctrl-C to stop
swift test          # run the tests
```

## Structure

- `Sources/BezeletCore`: geometry, folder listing, file transfer and settings, without UI
- `Sources/Bezelet`: the AppKit app. `IslandController` owns the tapes and the island. Each feature is a `Utility` with its own tape; `ExplorerUtility` is the first one.

## License

MIT
