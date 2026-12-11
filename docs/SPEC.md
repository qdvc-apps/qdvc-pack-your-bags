# QDVC Pack Your Bags: specification

Status: **step 2 of the roadmap**: the first build of the macOS app (0.1.0). Every proposal
from step 1 was accepted by the owner, so all are now marked **Decided** and built. Decisions were
made in the conversation recorded in `ai-assistance-logs/`.

## 1. Purpose

A native macOS app that makes preparing and packing for an overseas trip fun, using 3D graphics. You
plan a trip, add bags and items to it (from a built-in catalogue of 3D objects), give them your own
names, decide what goes in which bag, and check each bag against the airline's allowance as you pack
and weigh it.

## 2. Decisions so far

| Topic | Decision |
| --- | --- |
| Platform | Native macOS app, Swift, SwiftUI and AppKit, built with SwiftPM and `scripts/build-app.sh --install` like the other QDVC macOS apps. |
| 3D engine | **Decided:** RealityKit, shown through SwiftUI's `RealityView`. SceneKit is soft-deprecated (WWDC 2025). |
| Minimum macOS | **Decided:** macOS 15 Sequoia (needed for `RealityView` on the Mac). Liquid Glass on macOS 26 when built with the macOS 26 SDK. |
| 3D models | **Decided:** every model is generated in code (stylised, rounded, "toy-like" low-poly shapes built from RealityKit mesh primitives and generated meshes). No external model files, and no import. |
| Storage | **Decided:** one file per trip, `Name.packyourbags`, containing JSON. The app is document-based: New, Open, Save, Duplicate and Recent work as in any Mac app. |
| App icon | **Decided:** a flatlay seen from above: a 2x2 grid of platforms on the Linen table, bags in the top-left and bottom-right cells (an open suitcase, a backpack) and other things in the others (a gingham shirt, a passport), drawn with thickness and shading. Draft E of `design/icon-options-flatlay/`. It replaced the first icon, an isometric suitcase on the "Sherbet" palette (`design/icon-options/`). |
| Bundle identifier | **Decided:** `qdvc.packyourbags.mac`. The trip file type is `qdvc.packyourbags.trip` (conforms to `public.json`). |
| Repository | **Decided:** `qdvc-apps/qdvc-pack-your-bags`, flat layout like `qdvc-progress-mac`. |

## 3. Object model

### 3.1 Levels and what may contain what

| Level | Can be placed in | Notes |
| --- | --- | --- |
| Level 1 bag | Nothing (stands on the floor), **Decided:** or another Level 1 bag | The bags an airline counts. Each one can be matched to an allowance. |
| Level 2 bag | A Level 1 bag | Organisers inside the big bags. |
| Inventory item | A Level 2 bag or a Level 1 bag | The Document folder accepts documents only. |

**Decided:** two more places an item can be, outside any bag:

- **Not packed yet** (the default for new objects), shown on the flatlay "floor".
- **Worn / carried** by a traveller (the jacket you wear on the plane, glasses, smart watch). Counts
  towards nothing, which is exactly why people wear the heavy coat.

### 3.2 Built-in catalogue

Default weights are estimates for planning only. Every object's weight can be overridden, either by
typing it or by weighing it on a kitchen scale.

| Kind | Level | Default weight (estimate) | Options |
| --- | --- | --- | --- |
| Weekender bag | 1 | 1.0 kg | |
| Backpack | 1 | 0.9 kg | |
| Suitcase | 1 | 3.5 kg | **Decided:** size: cabin (55 × 40 × 23 cm, 2.4 kg), medium, large |
| Travel pram bag (modelled after the Stokke/Babyzen YOYO) | 1 | 0.5 kg | |
| Sling bag | 1 | 0.3 kg | |
| Pouch | 2 | 0.05 kg | Colour; plain or striped in a second colour |
| Resealable plastic bag | 2 | 0.005 kg | The 1 litre liquids bag for cabin baggage |
| Document folder | 2 | 0.15 kg | Holds documents only |
| Trousers | item | 0.5 kg | |
| Shirt | item | 0.2 kg | |
| Underwear | item | 0.06 kg | |
| Socks | item | 0.05 kg per pair | |
| Belt | item | 0.15 kg | |
| Jacket / coat | item | 0.8 kg / 1.5 kg | Jacket or coat |
| Laptop | item | 1.4 kg | |
| Cable: IEC figure 8 | item | 0.15 kg | Plug type [1] |
| Cable: USB-C | item | 0.04 kg | Colour |
| Small tray | item | 0.1 kg | Colour |
| Plug adapter | item | 0.08 kg | **Decided:** from plug type, to socket type |
| Multi-port USB charging block | item | 0.3 kg | (Usually powered through the figure-8 cable) |
| Compact USB charging plug | item | 0.06 kg | Plug type [1] |
| USB fan | item | 0.15 kg | |
| Powerbank | item | 0.3 kg | **Decided:** capacity in mAh, shown as Wh; colour |
| Travel pram (modelled after the Stokke/Babyzen YOYO) | item | 6.0 kg | |
| Shampoo | item | 0.1 kg | **Decided:** volume in ml |
| Toothpaste | item | 0.08 kg | **Decided:** volume in ml |
| Toothbrush | item | 0.02 kg | |
| AirTag | item | 0.011 kg | |
| Health materials (bandages, throat lozenges) | item | 0.1 kg | |
| Comb | item | 0.02 kg | |
| Pocket tissues | item | 0.02 kg | |
| Toilet paper roll | item | 0.1 kg | |
| Pen and paper | item | 0.05 kg | |
| Glasses (spectacles) | item | 0.03 kg | |
| Water bottle | item | 0.3 kg | |
| Smart watch | item | 0.04 kg | |
| Wireless charging cable | item | 0.06 kg | Colour |
| Microfibre cloth | item | 0.01 kg | Colour |
| Face mask | item | 0.005 kg | |
| Paperclip for ejecting SIM card | item | 0.001 kg | |
| Document: passport | item (document) | 0.04 kg | |
| Document: vaccination papers | item (document) | 0.01 kg | |
| Document: hotel booking | item (document) | 0.01 kg | |
| Document: other | item (document) | 0.01 kg | |
| Handbag (in the style of a Longchamp Le Pliage) | 1 | 0.25 kg | Colour |
| Travel router (similar to a UniFi Travel Router) | item | 0.089 kg | |
| Portable hard drive | item | 0.18 kg | |
| Baby sleep suit | item | 0.12 kg | Colour |
| Baby trousers | item | 0.07 kg | Colour |
| Baby shirt | item | 0.06 kg | Colour |
| Baby hat | item | 0.04 kg | Colour |
| Pack of nappies | item | 1.4 kg | Packaging colour; a consumable |
| Gift (boxed) | item | 0.4 kg | Wrapping colour |
| Gift (sachet) | item | 0.06 kg | Wrapping colour |
| Luggage scale | item | 0.12 kg | |
| Garbage bag | 2 | 0.02 kg | Colour; holds dirty laundry and wet things |
| Flip flops | item | 0.2 kg | Colour |
| Sneakers | item | 0.7 kg | Colour |
| Wired earphones | item | 0.02 kg | Colour; 3.5 mm jack or USB-C plug |
| Wireless earphones (in case) | item | 0.05 kg | Pack last |
| Baby sweater | item | 0.12 kg | Colour |
| Baby jacket | item | 0.25 kg | Colour |
| Baby sneakers | item | 0.12 kg | Colour |
| Baby wet wipes | item | 0.35 kg | Packaging colour; a consumable |
| Coathanger | item | 0.04 kg | White |
| Sunglasses | item | 0.03 kg | Frame colour |
| Body lotion | item | 0.25 kg | A liquid |
| Sunscreen | item | 0.12 kg | A liquid |
| Towel | item | 0.15, 0.5 or 0.8 kg | Small, medium or large; colour |
| Pills | item | 0.015 kg | Pill colour; a consumable |
| Throat lozenges (box) | item | 0.04 kg | A consumable |
| Foreign currency (cash) | item | 0.03 kg | A document, so it fits the document folder |
| Smart thermometer (a squircle, in the style of Eve's sensors) | item | 0.04 kg | Colour |
| Shaver (portable and cordless) | item | 0.13 kg | Colour; pack last |
| Smartphone | item | 0.19 kg | Case colour; pack last |
| Wallet | item | 0.09 kg | Colour; pack last |
| Wireless powerbank (magnetic, clips to the back of a phone) | item | 0.15 kg | Colour; capacity in mAh; a spare lithium battery |
| Laptop sleeve | 2 | 0.25 kg | Colour; holds the laptop |
| Reusable shopping bag (folded into its pouch) | 2 | 0.04 kg | Colour |
| Baby changing mat (folded) | item | 0.2 kg | Colour |
| Ethernet cable | item | 0.06 kg | Colour |
| USB-C multiport adapter | item | 0.08 kg | |
| Analog watch | item | 0.045 kg | Strap colour |
| Nail clippers | item | 0.03 kg | |
| Vest (a sleeveless knitted sweater, V-neck) | item | 0.25 kg | Colour |
| Set of keys | item | 0.06 kg | Key fob colour |
| Combination padlock | item | 0.05 kg | Colour |

[1] Plug type, chosen per object: Type I with earthing pin, Type I without earthing pin, Type G,
Type F. More types can be added later.

**Decided:** a generic "Other item" (a rounded box with a custom name, weight and colour) for
anything not in the catalogue, such as souvenirs.

Colours can be changed for bags, clothes and shoes (including the baby's), water bottles, the
smart watch's strap, the USB fan's accent, the pram's hood, gifts' wrapping, the nappies' and wipes'
packaging, the comb, towels, wired earphones, sunglasses' frames, pills, USB-C cables, the shaver, the
smartphone's case, the wallet, the wireless charging cable, the smart thermometer, the microfibre cloth,
the wireless powerbank, the baby changing mat, the ethernet cable, the small tray, the powerbank, the
analog watch's strap, the key fob, the padlock and Other items. Shirts (and the baby's shirt) can be plain or checkered
(gingham in their colour), and pouches plain or striped (their colour and a second one).

Anything can be **replaced with another kind** (bags with bags of the same level, items with items),
keeping what's inside it, its place, cluster, owner and tick: for example, the large suitcase for the
weekender bag. A **cluster** can be moved, with everything in it, to another bag, a traveller, or Not
packed yet.

The weekender is a soft-structured duffel (leather base, handles with a wrap, D-rings and a shoulder
strap); the pram bag is a padded protective bag with a pram on the front; the IEC cable has a slim
moulded plug at the wall end and a figure-8 (C7) connector at the other.

### 3.3 Per-object properties

Every object added to a trip has: kind, custom name ("Alice's toothbrush", "MacBook Pro",
"Backup shampoo"), where it is (container, Not packed yet, or **Decided:** worn by a traveller),
weight (default, typed or weighed), notes, and the kind's options (plug type, size and so on).

**Decided** additions:

- **Quantity**, so "Socks × 5" is one object drawn as a neat stack, rather than five objects.
- **Owner** (a traveller), with a colour, so a family trip can tell Alice's things from Bob's.
- **Packed** tick, separate from where the object is planned to go, so the plan and the progress are
  both visible.
- **Pack last** flag for things used until departure (toothbrush, chargers, glasses), which gives a
  "before you leave" list.

## 4. Airline bags and allowances

For each trip you list the airline's baggage allowances and match each Level 1 bag to one of them.

An allowance has: a name ("Checked bag 1", "Cabin bag"), the airline, a kind (checked, cabin,
personal item, special item such as a pram), and a maximum weight. **Decided:** optional maximum
dimensions (L × W × H, or a linear total in cm) checked against the bag's size; a piece count; and a
traveller, for family trips.

A trip can
list several flights, each with its own allowances. A bag's limit is then the strictest one on the
journey.

## 5. Views

1. **Flatlay.** Every object in the trip laid out neatly ("knolling"), grouped by bag, kind or owner.
   Each cluster stands on a grey platform with its label along the front edge. Level 1 bags stand
   upright, as when packed; suitcases lie opened up. By bag:
   - the bags' clusters sit on a **Checked luggage** mat and a **Cabin luggage** mat. A bag's class
     comes from the allowance it's matched to (a special item counts as checked); without one, it's
     chosen in the inspector ("Travels as"), or guessed from the kind (medium and large suitcases and
     the pram bag are checked; the rest are cabin);
   - inside a cluster, each bag with things in it (a pouch, a folder, a bag inside a bag) is a
     **sub-cluster** with its contents, and so is each **named cluster**: a group of things in one place
     that the person names ("Night things"), made from the outline's context menu or the inspector;
   - tall things go to the back within a cluster, and rows are spaced so that nothing tall hides a
     label behind it. The mats and the clusters on the table stay in trip order, so they don't swap
     places when their contents change.
   Labels are bigger than before: 6.4 cm on the mats, 4.5 cm on clusters, 3.1 cm on sub-clusters.
2. **Packed.** The Level 1 bags stand side by side, closed, in the same rows and order as their
   clusters in the flatlay (by bag), so switching views moves things as little as possible. Clicking a bag opens it and lays out its
   contents as a flatlay. Level 2 bags inside it appear closed, and clicking one opens it in the same
   way. A breadcrumb (Trip › Suitcase › Toiletry pouch) leads back out.
3. **Outline and inspector (Decided).** A sidebar tree of the trip (bags, their contents, unpacked
   objects) for fast keyboard editing, and an inspector for the selected object. Selecting in the
   outline selects in 3D, and the other way round: the outline unfolds to the selection and scrolls
   to it, and in 3D a pin bobs over it. Clicking a bag's or a named cluster's platform selects it.

Between the flatlay and the packed views (and when opening a bag), things fly out of their bags to
their places and back in, shrinking as they go in. Suitcases close their lid and stand up onto their
wheels, or lie down and open. Things packed or taken out with a drag fly in or out the same way.
The camera moves on the same clock as the things, and a slow frame pauses the animation rather than
skipping part of it.

Packing is done by dragging an object onto a bag, in the 3D view or in the outline, or with a
"Move to" menu.

Things are added with the **Add Items** picker (the + button, or ⇧⌘A): a search field that also
knows other words ("diaper", "stroller", "wifi"), category chips, and a tile with a little 3D picture
for each kind. Clicking a tile adds one to the bag chosen at the bottom (the selected or open bag by
default), and the picker stays open for more.

The table the 3D view is set on comes in six colours (Linen, Sage, Blush, Sky, Slate and Oak), each
with a dark version used automatically in Dark Mode. Choose one in View › Table Colour or from the
palette button in the 3D view.

Switch views with the toolbar or the View menu: Flatlay ⌘1, Packed ⌘2, Weigh-in ⌘3, Checklist ⌘4.
The View menu also has Show Everything (⌘0), Zoom In (⌘=), Zoom Out (⌘−) and Look Straight Down.
The 3D view pans with a two-finger scroll (or a mouse wheel) and zooms with a pinch or ⌘-scroll;
dragging moves things only. Right-clicking something in 3D shows the same menu as in the outline, with
"Show in Sidebar" in place of "Show in 3D". Double-clicking a Level 1 bag in the outline, in the
flatlay, zooms to its mat. **Packed colours** (in the 3D view's toolbar) show everything in grey, and
what's ticked off as packed in green. The search box sits at the top of the outline, and a filter at
its foot shows everything, only what's not packed yet, or only what's packed (keeping the bags around
each match, to show where it is).

## 6. Weighing workflow

The usual loop: pack some things, weigh a Level 1 bag, compare it with its allowance, pack more, weigh
again. The **Weigh-in** panel (one per Level 1 bag) supports it:

- A large gauge: the latest reading against the allowance, with a green / amber / red band
  (**Decided:** amber from 90 %).
- **Forecast:** the bag's weight from its empty weight plus the weights of its contents, so you can
  see the effect of a change before getting the scale out again.
- **Enter reading:** type the number the luggage scale shows. Each reading is kept with its time.
- **Since last weigh-in:** what was added or removed since the previous reading, and how far the
  reading differs from the forecast (which helps to correct the estimated weights).
- **Headroom:** "2.3 kg to spare" or "1.1 kg over", in kg (**Decided:** pounds as an option).
- **Decided:** suggestions when a bag is over: "Moving Laptop (1.4 kg) to Backpack brings Suitcase
  under 23 kg", only to bags with room to spare.

## 7. Extra features

All of these are built.

1. **Destination plug check.** Set the countries the trip visits. The app knows their socket types
   and warns when a charger, figure-8 cable or compact USB plug won't fit and no matching adapter is
   packed.
2. **Cabin-rule warnings.** Powerbanks and spare lithium batteries in checked bags, powerbanks over
   100 Wh, or liquids over 100 ml in the cabin, or outside the resealable bag. Shown as reminders,
   since rules vary by airline and airport.
3. **"Where's my…?"** Search for an object and the 3D view flies to it, showing its path (Backpack ›
   Document folder › Passport).
4. **Duplicate trip** as a starting point for the next one, and a **return-trip copy** that keeps the
   bags and lets you mark consumables used up and souvenirs added.
5. **Clothing quantities from trip length** (for example, socks = nights + 1) as a one-click
   suggestion.
6. **Packing list export** as Markdown or PDF, per bag, for printing or sharing.
7. **AirTag badge** on any bag that contains an AirTag.

## 8. Answers to the step 1 questions

All yes: Level 1 bags can go inside Level 1 bags; there is a worn or carried place per traveller (not
for Level 1 bags); objects have owners; trips can have several flights, each with its own allowances,
and a bag's limit is the strictest; objects have quantities; "packed" is a tick separate from where an
object is planned to go, with a "pack last" flag; allowances have optional size limits and suitcases
come in three sizes; plug adapters record the plug they take and the socket they fit. All the extra
features in section 7 are built.

## 9. Not yet done

- Hover labels in 3D (names show in the outline, inspector and checklist instead).
- Named clusters in the packed view's closed bags: they show when the bag is opened, not on the
  row of closed bags.
- The travel pram is shown unfolded; there's no folded version for when it's in its bag.
- Importing your own 3D models (decided against in step 1: all models are built in code).
