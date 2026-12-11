# Changelog

## 0.5.2

- The sidebar can show everything, only what's not packed yet, or only what's packed (a filter at its
  foot); the bags around each match stay, to show where it is.
- The small tray and the powerbank can be recoloured.
- New: analog watch, nail clippers, vest (a sleeveless knitted sweater), set of keys and combination
  padlock.

## 0.5.1

- New app icon: a flatlay of an open suitcase, a shirt, a passport and a backpack on four platforms
  (draft E).
- New: wireless powerbank (magnetic; the same cabin rules as any powerbank, with its capacity), laptop
  sleeve and reusable shopping bag (organisers), baby changing mat, ethernet cable and USB-C multiport
  adapter.
- The wireless charging cable, smart thermometer and microfibre cloth can be recoloured.

## 0.5.0

- Right-click something in the 3D view for the same menu as in the outline, with "Show in Sidebar"
  (which scrolls to it and flashes its row) instead of "Show in 3D".
- Replace With: swap an object for another kind (bags for bags of the same level, items for items),
  keeping what's inside it, its place, cluster, owner and tick.
- Clusters can be moved, with everything in them, to another bag, a traveller or Not packed yet: from
  their menu, the inspector, or by dragging them in the outline.
- The view pans with a two-finger scroll (or a mouse wheel) instead of dragging; ⌘-scroll zooms.
- Packed colours, in the 3D view's toolbar: everything grey, except what's ticked off, in green.
- Double-clicking a Level 1 bag in the outline zooms the flatlay to its mat.
- New: smart thermometer, shaver, smartphone and wallet. The smart watch charging puck cable is now a
  wireless charging cable (a round charging pad with a USB-C cable); existing trips keep theirs.
- USB-C cables can be recoloured; pouches can be striped in a second colour.
- The search box is at the top of the outline, and the "ticked off" footer has a background, so the
  rows no longer show through it.

## 0.4.3

- Faster frames while things move: each model's parts are merged into one mesh per colour, so it's
  drawn with a few draw calls instead of one per part, and each object has one collision box
  instead of one per part.
- The view-change log also reports the time spent in the scene's own code and how many things are on
  the table, and marks frames over 100 ms as signpost events, to tell our code from RealityKit's.
- Icon draft E: option A's layout in option D's colours, with things that have thickness, shading and
  highlights.

## 0.4.2

- Bags no longer seem to hang in mid-air between views: a thing jumps only as high as it moves across
  the screen (bags that keep their place barely lift), and every arc follows the thing's progress, so
  nothing rises straight up before it moves across.
- The time step is limited only in the first frames after a change; later slow frames no longer
  leave the animation behind.
- The view-change log also says when each long frame happened.
- Four drafts for a new icon showing the flatlay, in `design/icon-options-flatlay/`.

## 0.4.1

- Switching between Flatlay and Packed keeps things in the same places: the packed view stands the
  bags in the same rows and order as their clusters in the flatlay, and the luggage mats and clusters
  keep trip order instead of being sorted by size, so they no longer swap places when you pack.
- Smoother view changes: models that leave the table are kept and reused, the models and labels the
  next view needs are built ahead in idle moments, the camera moves on the same clock as everything
  else, and a slow frame pauses the animation instead of making it jump.
- `LogSceneTransitions` (a hidden setting) logs each view change's frame times.

## 0.4.0

- 17 new things: wired earphones (3.5 mm jack or USB-C), wireless earphones in their case, towels
  (small, medium or large), baby wet wipes, a coathanger, foreign currency (cash), body lotion,
  sunscreen, pills, throat lozenges, flip flops, sneakers, baby sneakers, a baby sweater, a baby
  jacket, sunglasses and a garbage bag (a Level 2 bag, for laundry).
- Flatlay: bigger labels, and clusters spaced so tall things never hide a label; tall things go to
  the back. Bags' clusters sit on Checked luggage and Cabin luggage mats ("Travels as" in the
  inspector, or from the bag's allowance). Bags with things in them become sub-clusters, and named
  clusters can be made in any bag or place (outline context menu or inspector), with drag and drop.
- Selection is shared both ways: clicking in 3D unfolds and scrolls the outline to it; selecting in
  the outline shows a pin over it in 3D. Clicking a bag's or a cluster's platform selects it.
- Animated transitions: things fly in and out of their bags between views, and suitcases close and
  stand up, or lie down and open.
- Shirts can be checkered. The comb's colour can be changed. The weekender is now a duffel, the pram
  bag a soft protective bag with a pram on it, and the IEC cable has a moulded plug and a figure-8
  connector.
- Fixed: things inside a bag no longer have "Not packed yet" at the start of their path.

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
