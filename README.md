# QDVC Pack Your Bags

<img src="Resources/AppIcon.svg" alt="App icon: a flatlay of an open suitcase, a shirt, a passport and a backpack on four platforms" width="128" align="right">

A native macOS app that makes preparing and packing for an overseas trip fun, using 3D graphics.

Plan a trip, add bags and items from a built-in catalogue of 3D objects and give them your own names
("Alice's toothbrush", "MacBook Pro"), put items into pouches and pouches into suitcases, and match
each bag to the airline's allowance. While packing, the weigh-in board helps with the usual loop: pack
some things, weigh the bag, compare it with the allowance, pack more, weigh again.

Part of the [QDVC](https://github.com/qdvc-apps) suite.

## Features

- **Flatlay:** every object in the trip laid out neatly, in clusters on grey platforms, grouped by bag,
  category or owner. By bag, the bags' clusters sit on **Checked luggage** and **Cabin luggage** mats;
  a pouch with things in it, and any **named cluster** you make ("Night things"), is a sub-cluster.
  Bags stand up; suitcases lie open. Big labels, spaced so nothing tall hides them.
- **Packed:** the bags standing side by side, in the same rows and order as in the flatlay, so
  switching views moves things as little as possible. Click a bag to open it and see its contents laid out;
  click a pouch or folder inside to open that too. A breadcrumb leads back out.
- **Animated:** between views, things fly out of their bags and back in; suitcases lie down and open,
  or close and stand up.
- **Selection in step:** click something in 3D and the outline unfolds to it; select it in the outline
  and a pin bobs over it in 3D. Right-click something in 3D for the same menu as in the outline, with
  "Show in Sidebar"; double-click a bag in the outline to zoom the flatlay to its mat.
- **Look around** with a two-finger scroll (or a mouse wheel); pinch or ⌘-scroll to zoom.
- **Packed colours:** one click shows everything in grey, except what's ticked off, in green.
- **Switch views** from the toolbar or the View menu: Flatlay ⌘1, Packed ⌘2, Weigh-in ⌘3, Checklist ⌘4.
- **Add Items** picker (⇧⌘A): search (it knows "diaper", "stroller", "wifi"…), category chips, and a
  little 3D picture of every kind.
- **Table colours:** Linen, Sage, Blush, Sky, Slate or Oak, dark automatically in Dark Mode.
- **88 kinds of thing,** from passports and plug adapters to sneakers, sunscreen, nappies and a baby's
  puffer jacket, built in 3D in code. Many can be recoloured; shirts can be checkered and pouches
  striped; towels come in three sizes; wired earphones have a 3.5 mm or USB-C plug.
- **Replace With:** swap anything for another kind (the large suitcase for the weekender) and keep
  what's inside it. Clusters can be moved, with everything in them, to another bag.
- **Packing by dragging:** drag things onto a bag, a group or the "Take out" zone, in 3D or in the outline.
- **Weigh-in board:** a gauge per bag against its allowance, scale readings with history, what went in
  or out since the last weigh-in, and suggestions such as "Move MacBook Pro (1.6 kg) to Day backpack".
- **Checks:** plugs against the sockets at your destinations (and whether you packed an adapter),
  powerbanks in checked bags, powerbanks over 100 Wh, liquids over 100 ml or outside the resealable bag
  in the cabin, bags over their weight or size limits, and allowances shared by too many bags.
- **Checklist:** things to pack last ("Before you leave"), progress per bag, and which bags have an AirTag.
- **"Where's my…?"** search, at the top of the outline, which opens the bags around what you're looking for,
  and a filter at its foot for what's packed or not packed yet.
- **Travellers** who own things and wear or carry them, flights with their own allowances, and pounds
  or kilograms.
- **New Trip From This** and **Return Trip** (reversed flights, consumables left out), clothing
  quantities from the trip's length, and the packing list as Markdown or PDF.

All 3D models are generated in code with RealityKit; there are no model files.

## Requirements

- macOS 15 Sequoia or later (Liquid Glass on macOS 26 and later, when built with the macOS 26 SDK).
- Full Xcode to build (not just the Command Line Tools).

## Building

```
scripts/build-app.sh --install     # builds, signs ad hoc, and copies to ~/Applications
swift test                         # tests of the core (also run on Linux)
```

Open `sample-trips/Singapore family trip.packyourbags` to see a trip with things to fix.

## Repository layout

```
Sources/PackYourBagsCore/    the trip model, rules, checks, layout and packing list (Foundation only)
Sources/QDVCPackYourBags/    the macOS app: SwiftUI, AppKit and RealityKit
Tests/PackYourBagsCoreTests/ tests of the core
Resources/                   Info.plist (with the .packyourbags document type) and the app icon
scripts/build-app.sh         builds and signs the .app
tools/make_icon.py           generates Resources/AppIcon.svg and AppIcon.icns
sample-trips/                a sample trip
docs/SPEC.md                 requirements and decisions
docs/MAINTENANCE.md          how it fits together, and traps to avoid (from QDVC Cursed Knowledge)
design/icon-options/         the drafts the first icon (a suitcase) was chosen from
design/icon-options-flatlay/ the drafts the current icon (E, a flatlay) was chosen from, and their script
cursed-knowledge-reports/    reports for the QDVC Cursed Knowledge repo
ai-assistance-logs/          records of AI-assisted development sessions
```
