# QDVC Pack Your Bags

<img src="Resources/AppIcon.svg" alt="App icon: a rounded pastel-blue suitcase with stickers and a passport" width="128" align="right">

A native macOS app that makes preparing and packing for an overseas trip fun, using 3D graphics.

Plan a trip, add bags and items from a built-in catalogue of 3D objects and give them your own names
("Alice's toothbrush", "MacBook Pro"), put items into pouches and pouches into suitcases, and match
each bag to the airline's allowance. While packing, the weigh-in panel helps with the usual loop: pack
some things, weigh the bag, compare it with the allowance, pack more, weigh again. You can see the trip
as a flatlay of everything, or packed away into bags, opening each bag to see its contents.

Part of the [QDVC](https://github.com/qdvc-apps) suite.

## Status

Planning (step 1 of the roadmap). The requirements, decisions and open questions are in
[docs/SPEC.md](docs/SPEC.md). The app icon is final. The app itself is built in step 2.

| | |
| --- | --- |
| Platform | macOS 15 Sequoia or later (Liquid Glass on macOS 26) |
| Built with | Swift, SwiftUI, AppKit and RealityKit, as a Swift package |
| 3D models | All generated in code; no external model files |
| Trip files | `Name.packyourbags` (JSON), one per trip |

## Repository layout

```
docs/SPEC.md                 requirements, decisions and open questions
docs/MAINTENANCE.md          the icon generator, and traps to avoid (from QDVC Cursed Knowledge)
tools/make_icon.py           generates Resources/AppIcon.svg and AppIcon.icns
Resources/                   app icon (Info.plist and entitlements follow in step 2)
design/icon-options/         the four draft icons the final one was chosen from
cursed-knowledge-reports/    reports for the QDVC Cursed Knowledge repo
ai-assistance-logs/          records of AI-assisted development sessions
```

## App icon

```
python3 tools/make_icon.py --preview
```

Needs `rsvg-convert` (`brew install librsvg`). See [docs/MAINTENANCE.md](docs/MAINTENANCE.md).
