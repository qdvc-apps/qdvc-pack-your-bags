# Changelog

## 0.3.0

- New things to pack: a handbag in the style of a Longchamp Le Pliage, a travel router like the
  UniFi Travel Router, a portable hard drive, a baby sleep suit, trousers, shirt and hat, a pack of
  nappies, a boxed gift, a gift sachet and a luggage scale. Gifts have their own category.
- Colours can be changed for clothes, water bottles, the smart watch's strap, the USB fan's accent,
  the pram's hood, gifts and nappies, as well as bags.
- Add Items picker (the + button or ⇧⌘A) replaces the Add menu: search with synonyms, category chips,
  3D thumbnails rendered offscreen, and a choice of where new things go.
- Six table colours (Linen, Sage, Blush, Sky, Slate, Oak), each with a Dark Mode version, in
  View › Table Colour and the 3D view's palette button. Linen is the default; the old near-white table
  is gone.
- The toilet roll stands on end.

## 0.2.0

- New 3D models with real silhouettes: a half-moon sling bag with strap, D-rings and zips; briefs;
  a pair of socks with heels, toes and cuffs; a jacket (and a coat) laid flat with sleeves; an unfolded
  travel pram with frame, double wheels, seat, hood and basket; also trousers, a folded shirt, a duffel
  weekender, the backpack, a coiled belt, coiled cables, bottles, glasses and the toilet roll. They're
  built with a small mesh toolkit (`MeshKit`: extruded outlines, tubes and straps, lathe shapes).
- Flatlay: Level 1 bags stand upright and suitcases lie opened up; each cluster stands on a grey
  platform with its label along the front edge, where objects can't hide it.
- View menu: Flatlay ⌘1, Packed ⌘2, Weigh-in ⌘3, Checklist ⌘4, Show Everything ⌘0, Zoom In ⌘=,
  Zoom Out ⌘−, Look Straight Down.

## 0.1.0

- First build of the macOS app (macOS 15 and later): a document-based SwiftUI app with one
  `.packyourbags` JSON file per trip, an outline, an inspector, and a RealityKit 3D view with every
  model generated in code.
- Flatlay (grouped by bag, category or owner) and Packed views (bags standing; click to open a bag
  and its organisers), with packing by dragging in 3D or in the outline.
- Weigh-in board: gauges against allowances, scale readings with history, changes since the last
  weigh-in, and move suggestions for bags that are over.
- Checks for plugs against destination sockets and adapters, powerbanks, liquids, laptops, weight,
  size and shared allowances; a checklist with "pack last" items, progress and AirTags.
- Travellers, flights and allowances; "Where's my…?" search; New Trip From This, Return Trip,
  clothing quantities from the trip's length; Markdown and PDF packing lists; a sample trip.

## 0.0.1 (planning)

- Draft specification: object model, built-in catalogue with estimated weights, allowances, views,
  the weigh-in workflow, proposed extra features and open questions (docs/SPEC.md).
- Decided: RealityKit on macOS 15 or later, 3D models generated in code only, and one
  `.packyourbags` JSON file per trip.
- App icon: a rounded isometric pastel suitcase in the "Sherbet" palette, chosen from four drafts.
  `tools/make_icon.py` writes the 16 and 32 px sizes in the classic icns formats (the fix from QDVC
  Articulate), so small icons aren't garbled in Finder.
