# CiteChecker

A Mac app (AppKit and SwiftUI, Swift Package) with two jobs, each started by dropping files on its window: checking a
skeleton's authorities against Find Case Law, and making a court bundle from PDFs. See README.md.

## Where the code came from

Taken out of Fern (`../Fern`) at its commit in `scripts/fern-base`; the two should stay the same where they share code.
A fix made here belongs in Fern too, and Fern's in here: compare against the base commit.

| Here | Fern |
|---|---|
| `Sources/CiteKit` | `Sources/FernAuthorities` (the "Fern" in user-facing words made "CiteChecker") |
| `Tests/CiteKitTests` | `Tests/FernAuthoritiesTests` |
| `Sources/BundleKit/PDFBundle.swift`, `PDFPages.swift`, `DocumentDate.swift` | `FernPDF`, `FernCore` |
| `Sources/BundleKit/PDFProduction.swift` | a part of `FernPDF/PDFProduction.swift`, without Fern's markup engine |
| `Sources/CiteChecker/AuthoritiesReading.swift`, `ReportModel.swift`, `BundleView.swift` | `Sources/Fern` (the windows redone) |

The bundle maker takes PDFs only (Fern's also converts Word, email and pictures). Word documents are read with
DocxKit, the package (Fern mirrors its code in FernDocx).

## Building and checking

- `swift test`; `scripts/build.sh [--test] [--install] [--open]`.
- To see the window, never capture the screen: `CITECHECKER_SNAP=<folder>` makes the app draw its own window to
  PNGs, invisible and without taking the keys, then quit: `empty`, and with `CITECHECKER_SNAP_SKELETON=<file>`
  `ready`, `report` and (with `CITECHECKER_SNAP_ROW=n`) `detail`; then `bundle-empty`, and `bundle` with
  `CITECHECKER_SNAP_BUNDLE=<folder>`; `about.txt` is the About panel's credits. With
  `CITECHECKER_FIXTURES=Tests/CiteKitTests/Fixtures` it never reaches the web; `CITECHECKER_SNAP_DARK=1` for dark. Run the
  built binary: `build/CiteChecker.app/Contents/MacOS/CiteChecker`.
- To use the window as a person would, `scripts/probe.sh scripts/probe/tour.txt`: the app plays the script on screen
  (files dropped through the window's own drop handling, clicks at window points, keys, menus; the steps are listed in
  `Probe.swift`), with Find Case Law answered from the tests' judgments, and writes pictures of its own window, its
  state and `log.txt` (✗ for a step that failed) to the folder it prints. Take a click's point from a picture: points
  are the picture's pixels halved. The panels can't be driven: in a probe they save into the run's `saved/`. The
  window comes to the front while it runs. `tour.txt` goes through both jobs, every button of the report included.
- `scripts/screenshots.sh` remakes the README's pictures in `docs/` from `scripts/probe/screenshots.txt` (the sample
  skeleton and bundle only, never a real case), light and dark.
- `scripts/make-authorities.py` remakes the test skeleton; `swift scripts/make-icon.swift` the icon.

## Conventions

The look follows Inkling's (`../Inkling`, `Theme.swift`): one surface under a transparent title bar with the mode
switch in it, a list beside a detail pane, a thin footer, quiet buttons with symbols, the accent from the icon.

As Fern's: plain British English in comments and docs that say why; lines about 120 characters; Swift Testing; Swift
5 language mode; windows made in code set `isReleasedWhenClosed = false`. Commit messages are one line: the area, a
colon, what's different for the user and why.
