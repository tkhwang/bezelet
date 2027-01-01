# Contributing

## Build and run

Needs macOS 14 or later and the Xcode Command Line Tools with Swift 6.0 or later; Xcode itself is not needed.

Build the app and open it:

```sh
./scripts/build-app.sh
open dist/Bezelet.app
```

After a rebuild, quit the running Bezelet from the menu bar icon first; otherwise `open` keeps the old one.

For development:

```sh
swift build         # debug build
swift run Bezelet   # build and run without the app bundle, Ctrl-C to stop
swift test          # run the tests
```

## Structure

- `Sources/BezeletCore`: geometry, folder listing, file transfer and settings, without UI
- `Sources/Bezelet`: the AppKit app. `IslandController` owns the tapes and the island. Each feature is a `Utility` with its own tape; `ExplorerUtility` is the first one.

## Release

Merging the pull request that release-please keeps open publishes a GitHub release. `.github/workflows/release.yml` then attaches the signed and notarized app to it and updates the cask in [tkhwang/homebrew-tap](https://github.com/tkhwang/homebrew-tap) from `packaging/homebrew/bezelet.rb`.
