# Maintenance

## 1. How it fits together

### 1.1 Modules

- **`PackYourBagsCore`** (Foundation only, builds and tests on Linux): the trip model and its JSON
  file format (`Model/`), the rules (`Logic/Hierarchy.swift`: what may go where; `Weights.swift`:
  forecasts, weigh-ins, move suggestions; `Checks.swift`: plugs, cabin rules, weight and size;
  `Transforms.swift`: search, new and return trips, clothing quantities, the packing list) and the
  3D layout (`Layout/Layout.swift`), which is pure geometry so it can be tested.
- **`QDVCPackYourBags`** (macOS): a SwiftUI `DocumentGroup` app. `App/` holds the document and the
  per-window UI state; `Window/` the split view, outline and inspector; `Scene/` the RealityKit view;
  `Panels/` the weigh-in board, checklist and sheets; `Support/` bindings, colours and export.

### 1.2 Documents and undo

Each trip is a `.packyourbags` file of JSON (`TripCodec`). `TripDocument` is a value-type
`FileDocument`, so SwiftUI registers undo and marks the document edited for every change made through
the binding. That is why:

- Every control writes through `guarded()` or an equivalent equality check. An unchanged value written
  back would otherwise add an undo step and dirty the document.
- Text fields (`CommitTextField`, `WeightField` and others in `Support/Bindings.swift`) write only when
  editing ends, so a name is one undo step and the 3D scene doesn't rebuild on every keystroke.
- View state (mode, selection, open bags, camera) lives in `TripUIState`, not in the file.

`FileDocument` is deprecated in the macOS 27 SDK in favour of the new `Document` protocol, which needs
macOS 27 and has no automatic undo. Keep `FileDocument` while the app supports macOS 15 and accept the
deprecation warning.

The file format has a `schemaVersion`. Every field except IDs and kinds is optional when reading, so
older files keep opening. A file from a newer version is refused with a message. `ObjectKind` raw
values are stored in files, so never rename them.

### 1.3 The 3D view

`LayoutEngine` (core) decides where everything goes, in metres on a table: x to the right, z towards
the viewer. Layouts are trees of `Node`s: an object, or a `Group` of nodes. Level 0 groups are the
checked and cabin luggage mats, level 1 the clusters (one per bag, worn, not packed yet), level 2 and
deeper the sub-clusters (bags with contents, and the person's named clusters, `Trip.clusters`).
`layOut(_:root:)` lays a group out in rows (a Level 1 bag first, then groups, then things; tall ones
first, then the biggest), puts the result on a platform (`Style`: padding, label footer and platform
thickness per level) and returns the placements and regions relative to its corner; each platform
raises what's on it, so placements carry a `y` and regions a `baseY`. Rows are spaced by `Laid.hide`:
how far behind itself the next row can hide the table at the angled view's pitch (0.8 × height), so a
row with labels in it is never hidden by tall things in front. The table itself and the luggage mats
keep their members in trip order (`Group.keepsOrder`) instead of sorting by size, so clusters don't
swap places when their contents change. Each layout also records its rows (`Laid.arrangement`: group
ID → rows of member keys, where a bag's cluster has the bag's key), and the packed view is laid out
with the flatlay's (by bag) as hints, so its bags and clusters keep the flatlay's rows and order and
switching views doesn't send them flying across the table. Labels sit along each region's front
edge. Level 1 bags stand upright as in the
packed view, except suitcases, which lie open (`RestPose.open`: lid beside the base, so the footprint
is twice the width and the height is half the depth). The **packed** view stands the Level 1 bags in a
row (suitcases closed), with what's worn and what's not packed yet in front of them. With a bag open,
it shows the bag on the left (a suitcase open) and its direct contents on a platform, with organisers
closed and drop zones for "Take out" and "Move to <parent>".

`SceneController` turns a layout into RealityKit entities. It keeps one entity per object (named
`obj:<uuid>`) and rebuilds it only when its look changes (kind, options, stack size, pose, AirTag
badge). Changes are animated by its own tweens (`Tween`, stepped every frame by `tick`, which
`TripSceneView` calls from a `SceneEvents.Update` subscription), because RealityKit's `move(to:)`
can't follow an arc or a moving target:

- things on the table before and after glide along an arc;
- things that leave the table fly into the nearest container still shown (aiming at its "mouth",
  which follows the container as it moves) and are removed; things that arrive fly out of the nearest
  container that was shown, or pop up;
- a suitcase going from open to standing swings its lid (the child entity named "lid", on a hinge
  along the spine) over the base, then turns a quarter turn about x onto its wheels, and the standing
  model replaces it; the other way round, the open model (closed, standing) lies down and opens.
  `closedRigTransform` gives the open model's transform for a given standing one.

A new change first finishes the running tweens (glides just stop where they are). The camera moves
on the same clock (its own tween, not RealityKit's `move(to:)`). In the first three frames after a
change, `tick` advances the clock by at most `maxStep` (a 20 fps frame) per frame, so what's left of
the set-up stall doesn't eat the start of the animation; after that it follows the real time, so a
slow frame mid-way doesn't leave things behind schedule.

Every arc's height follows the eased progress (`sin(π·k)`), so a thing moves along the same arc
whatever the timing; with the height on the linear time and the position eased, it went up nearly
straight, dashed across and came down nearly straight. In a change of view, a thing's arc is as high
as it moves **across the screen** (`screenTravel`: its position relative to each layout's centre and
size, since the camera frames each layout in turn), not across the table: because the packed view
follows the flatlay's arrangement, a bag can move a metre or two on the table while keeping its
place on screen, and a jump as high as the table distance made it seem to hang in the air while
the camera followed it. Jumps into and out of bags still follow the distance on the table.

Building models (`ModelFactory`, `MeshKit`) and label meshes
(`generateText`) is slow and has to happen on the main thread, and a view change used to rebuild
every model coming into view and every label at once. That stalled the first frames, and because
the tweens were stepped by the real frame time, the animation then jumped ahead. So:

- a model leaving the table is **parked** (`park`) rather than thrown away, and `takeEntity` reuses
  it, keyed by `modelKey` (`builtKeys` remembers each entity's key); parked models for objects that
  are gone or look different are dropped (`pruneParked`);
- after each change, `queueWarmUp` lists the models not built yet in every pose an object can take
  (items flat, Level 1 bags standing, suitcases also open), and `tick` builds them for up to 4 ms per
  idle frame (no tweens, no drag);
- label meshes are cached by text, size and weight, and `prepare` queues the labels of the view most
  likely to come next (the other of Flatlay and Packed) to be built in idle frames too;
- the standing suitcase that replaces the open one at the end of a close is taken before the
  animation starts.

To measure a view change, run `defaults write qdvc.packyourbags.mac LogSceneTransitions -bool YES`,
restart the app, and watch `log stream --predicate 'subsystem == "qdvc.packyourbags.mac"'`: each
change logs the time spent setting it up, the number of frames, the mean and longest frame times,
how many frames were slower than 45 fps, when each frame over 25 ms ended (seconds into the change)
and how long it took, how much of the time was spent in `SceneController`'s own code (in all, and in
its longest frame), and how many things are on the table. Scene updates are also marked as "Scene
update" signpost intervals, and frames over 100 ms as "Long frame" signpost events (Instruments,
Points of Interest / os_signpost). If the long frames aren't spent in our code, they're RealityKit's
(rendering, physics) or the system's: profile with Instruments' RealityKit Trace template.

Bag and named
cluster platforms have collision and are named `region:<uuid>`, so clicking one selects it. The
selection gets a plate underneath and a pin (a lathed teardrop) bobbing above it. The platforms and labels
(`generateText`, laid flat) are rebuilt when the regions change. The camera is a `PerspectiveCamera`
entity, framed from the layout's bounds, the view's aspect ratio and the pitch (about 53° angled, 82°
straight down), plus the user's zoom and pan.

**Input.** Clicks and drags on things come through entity-targeted SwiftUI gestures. Dragging only
moves things: the view pans with a two-finger scroll or a mouse wheel (`ScrollCatcher`, a background
`NSView` with a local event monitor for `.scrollWheel` events over its area, so the RealityView above
doesn't have to pass them on; `SceneController.scrollPan` turns points into metres at the camera's
distance), and ⌘-scroll zooms like pinching. For the right-click menu, `onContinuousHover` asks
`SceneController.selectableID(at:viewSize:)` what's under the pointer, which casts a ray from the
camera through the point (`Scene.raycast`, against the objects' collision boxes and the platforms);
the result is kept in `TripSceneView.hovered`, and `.contextMenu` shows `SceneItemMenu` for it (the
outline's menus with "Show in Sidebar" instead of "Show in 3D"). `flyRegion` with `flyRequest` frames
a region instead of an object: double-clicking a Level 1 bag in the outline, in the flatlay, fills the
view with its mat (`bag-<uuid>`), or centres on the bag where the grouping has no mats.

**Packed colours** (`SceneInput.packedColours`) recolour each object's entity: grey by lightness, or
green when it's ticked off. `applyTint` swaps the materials of every `ModelEntity` in the object's
entity, keeping the originals in an `OriginalMaterialsComponent` on each part and the current tint in
a `TintComponent` on the object's entity (components rather than dictionaries keyed by entity, so a
reused memory address can never pick up another model's materials). `show` applies it whenever an
entity becomes the one shown, so parked models and the suitcase swapped in after closing get it too.

### 1.4 The models

`ModelFactory` builds every model in code, in centimetres, resting on y = 0, in its resting pose:
items lie flat, Level 1 bags stand with their front towards +z, and the travel pram stands unfolded,
facing +x. The open suitcase is a separate model (`openSuitcase`), chosen by pose.

Simple parts are RealityKit primitives (rounded boxes, cylinders, spheres). Shapes that need a
silhouette use `MeshKit`, which builds meshes with `MeshDescriptor`:

- `extrude`: a 2D outline (rounded by Chaikin corner cutting) made into a slab with quarter-round
  edges, in one of three planes. Garments are outlines in x–z (underwear, socks, trousers, shirt,
  jacket and coat). The sling bag, backpack and pram hood are outlines seen from the front (x–y), and
  the weekender is its end profile (z–y) extruded along its length.
- `tube` and `strap`: round tubes and flat straps along Catmull–Rom curves (pram frame, handles,
  shoulder straps, zips, cables, the coiled belt).
- `lathe`: profiles turned about an axis (bottles, the toilet roll). `ring` is a torus (wheels,
  D-rings, glasses rims).
- `loft`: a tube whose elliptical section changes along the path (sneaker uppers, the sunscreen
  tube). `fan`: a patch from a centre to a ring of points (a shoe's opening, following its curve).
- `checkCells` and `tiles`: gingham for checkered shirts, as flat squares just above the garment
  (whole squares only, inside the outline), so no textures are needed.

These meshes use a `PhysicallyBasedMaterial` with `faceCulling = .none` (`Builder.soft`), and
`MeshKit` sets normals explicitly, so a triangle wound the wrong way still shows. When changing a
model, keep its catalogue size (`ObjectKind` in the core) in step: the layout uses it for the
footprint.

RealityKit draws every mesh part separately (and again for shadows), so a model of a dozen parts
costs a dozen draw calls a frame, and a whole flatlay thousands. `Builder.finish()` merges the parts
that share a material (each part is added with a key naming its material) into one mesh with one
part per material, in a single entity; `ModelFactory.model` returns `finish()`, and `attach` merges
the lid's builder on its own, so the lid still turns on its pivot. A part whose mesh can't be read
as triangles with normals is left as it is. Anything that needs to find a part of a model by name
must live under a pivot.

Input uses SwiftUI's entity-targeted gestures (`targetedToAnyEntity()`), so every object and the floor have an `InputTargetComponent` and collision shapes. A drag on an object
moves it across the table (`unproject(_:from:to:ontoPlane:)` with the plane y = 0), highlights the drop
target, and on release asks the core where it landed (`LayoutEngine.dropTarget`). A drag on the floor
does nothing (the view pans with a two-finger scroll; see "Input" in section 1.3). A pinch zooms.

This file and `ModelFactory.swift` don't import SwiftUI, because SwiftUI's `Material` would clash with
RealityKit's.

### 1.5 Clusters and the outline

A named cluster (`ItemCluster`: name and place) groups things in one place; objects point to it with
`clusterID`. It only counts while the object is in the cluster's place (`Trip.clusterID(of:)`), so
moving something elsewhere leaves its cluster without extra bookkeeping (`move` also clears it).
Removing a bag moves its clusters, with its things, to Not packed yet. The outline (`SidebarView`)
shows clusters as rows with their members; it's built from `DisclosureGroup`s whose folding is kept in
`TripUIState.collapsed`, so selecting something elsewhere can unfold the rows around it
(`unfold(around:)`) and scroll to it. A cluster moves with everything in it (`Trip.moveCluster`, to
the places in `destinations(forCluster:)`, where every member is allowed): from its menu, the
inspector's "Where", or by dragging its row (which carries `cluster:<uuid>`; `dropObjects` handles it).

The outline's menus are one list-level `contextMenu(forSelectionType:)` (`ObjectContextMenu` or
`ClusterContextMenu`), whose `primaryAction` (double-click or Return) zooms the flatlay to a Level 1
bag's mat. "Replace With" (`ReplaceMenu`) lists `Trip.replacementKinds(for:)`: bags of the same level
or other items, allowed where the object is (a document folder holds documents only); `Trip.replace`
keeps the ID, so the contents stay inside. "Show in Sidebar" (from the 3D view) calls
`TripUIState.revealInSidebar`, which clears the search, selects and unfolds, and asks the outline to
scroll to the row (`sidebarRevealRequest`) and flash it (`flashing`, about 1.4 s). The search field
is `.searchable(placement: .sidebar)`, at the top of the outline, placed by SwiftUI rather than as a
header above the list (see the sidebar glitch in section 4). The footer ("X of Y ticked off") has an
opaque bar background, so rows scrolling under it don't show through. It also holds the packed filter
(`TripUIState.packedFilter`, a `PackedFilter` from the core): rows are kept when they match or when
something inside them does (`PackedFilter.shows`), so a ticked bag stays when something in it isn't
packed yet; clusters with nothing shown are left out, and search results are filtered too. It's in the
footer rather than above the list for the same reason as the search field. "Show in Sidebar" sets
the filter back to All when it hides the row.

### 1.6 Table colours and the item picker

`TableTheme` holds each table colour's light and dark palette: table, platforms, labels, drop zones,
selection and drop highlights. It's stored with `@AppStorage("tableTheme")`, so every window and the
View menu share it. `TripSceneView` passes the palette for the current appearance to the scene, which
recolours the floor and rebuilds the platforms and labels when it changes.

The Add Items picker (`AddItemSheet`) shows a picture of each kind, drawn by `ThumbnailRenderer`:
an offscreen `RealityRenderer` (macOS 15) renders the model into a 256 px `.bgra8Unorm_srgb` Metal
texture against the theme's platform colour, and Core Image turns it into a `CGImage`. Thumbnails are
cached per kind and background, rendered one at a time, and the kind's SF Symbol stands in if
rendering fails. Search uses `ObjectKind.matches`, which also checks each kind's `searchTerms`.

### 1.7 First things to check on a Mac

The app was written without a Mac or a compiler. If something is off in 3D, check these first:

1. **The camera.** RealityView's virtual camera should render from the `PerspectiveCamera` entity
   (Apple's documentation: "You can add a perspective camera anywhere in your scene to control the
   point of view"). If the view seems fixed or wrongly framed, that's the place to look.
2. **Clicks and drags in 3D.** They need `InputTargetComponent` plus collision on the entity or an
   ancestor. Each object's entity gets one box around its visual bounds when it's built (not a shape
   per part, which made every moving object move a dozen shapes each frame).
3. **Text labels** lie flat by turning −90° about x. If they read upside down or mirrored, flip the
   angle in `SceneController.label`.
4. **Custom meshes** (`MeshKit`): if a shape looks inside out or too dark, check the normals in
   `extrude`, `tube` or `lathe`.
5. **Item picker thumbnails**: if they look too dark or washed out, the texture's colour space is the
   suspect (`ThumbnailRenderer.render`: try `.bgra8Unorm` with `CGColorSpace.sRGB`). If they stay as
   symbols, rendering threw; the first error stops further attempts.
6. **Animations**: if nothing moves between views (things jump), the per-frame subscription isn't
   firing; check `content.subscribe(to: SceneEvents.Update.self, ...)` in `TripSceneView`. If a
   change is still choppy, log its frame times (`LogSceneTransitions`, section 1.3): a long set-up
   or one long first frame points at building on the main thread; many slow frames with a short
   set-up point at rendering (the GPU) or at the update events not arriving every frame. If a
   suitcase's lid swings the wrong way or ends up beside the base, flip the angle's sign in
   `SceneController.setLid`; if it stands up upside down, flip the quarter turn in `closedRigTransform`.
7. **Selection in the outline**: List selection with tags inside `DisclosureGroup`s should highlight
   the row; if selecting in 3D doesn't scroll the outline, check the rows' `.id(_:)` and
   `ScrollViewReader` in `SidebarView`.
8. **Right-clicking in 3D**: if no menu appears over things, the hover hit test is missing them: check
   the ray in `SceneController.selectableID(at:viewSize:)` (it assumes a 30° vertical field of view,
   the camera's). If the menu is for the wrong thing, the hovered ID is stale.
9. **Scroll to pan**: if the table moves against the fingers, flip the signs in `scrollPan`; if the
   outline or the inspector pans the 3D view, the monitor's area check in `ScrollCatcher` is wrong.

## 2. App icon

`tools/make_icon.py` writes `Resources/AppIcon.svg` and `Resources/AppIcon.icns` (needs
`rsvg-convert`). `--preview` also writes `build/icon-preview.png` and `build/icon-sizes.png` (the icon
at 512, 128, 32 and 16 px; needs Pillow). The design is a flatlay: a 2x2 grid of platforms on the
app's Linen table, with an open suitcase (top left) and a backpack (bottom right), and a gingham
shirt (top right) and a passport with a boarding pass (bottom left), with Apple's template geometry,
matching the other QDVC apps. It's draft E of `design/icon-options-flatlay/` (whose script still draws
all five drafts, borrowing the template and the "Sherbet" colours from `make_icon.py`); the first
icon, an isometric suitcase, was chosen from `design/icon-options/`.

Each thing is seen from straight above but slightly from the front, so it has visible sides: `ext`
draws a shape's outline again and again a pixel or two lower in the side colour (optionally in bands,
such as the passport's cream pages between its covers), then `top` draws the top face with a gradient,
a highlight from the top left (`gloss`) and a light rim along its upper edge; `contact` adds a soft
shadow on the platform. Clip paths are named per shape (`c<id>`), so give a new shape its own id.

The 16 and 32 px images are written in the classic formats (`is32`/`s8mk`, `il32`/`l8mk`:
run-length-encoded RGB plus an alpha mask). Larger sizes are PNG. Don't put PNG under `icp4`/`icp5`:
Apple defines those codes as PNG, JPEG 2000 *or* raw RGB, and Finder's list view read the PNG bytes as
raw RGB, which showed as a garbled 16 px icon in QDVC Articulate (fixed there in commit `6d20951`,
which this generator copies). After a change, check the small sizes decode exactly, for example with
Pillow's independent reader:

```python
from PIL import IcnsImagePlugin
f = IcnsImagePlugin.IcnsFile(open("Resources/AppIcon.icns", "rb"))
f.getimage((16, 16, 1)).save("/tmp/icon16.png")   # compare with rsvg-convert -w 16 Resources/AppIcon.svg
```

Finder caches icons. `scripts/build-app.sh --install` touches the installed app so that Finder picks
up a new icon, and registers it with Launch Services for `.packyourbags` files. If an old icon
lingers, run `killall Finder Dock`.

## 3. Building

`scripts/build-app.sh` uses the shared QDVC toolchain block (keep it in step with the other macOS
apps): the newest Xcode when `xcode-select` points at the Command Line Tools, `xcrun swift build`,
and the SDK version written into the binary with `vtool` so the app gets Liquid Glass. The app is
ad-hoc signed and not sandboxed, like QDVC Response Letter.

`Package.swift` declares the platform as `.macOS("15.0")`, because the `.v15` constant only exists
from tools version 6.0 and the QDVC apps use tools version 5.10.

Collect all errors in one go: `scripts/build-app.sh 2>&1 | grep -E "error:" | sort -u`.

## 4. Traps to avoid (from the Cursed Knowledge document)

Read the "Swift, SwiftUI and AppKit (macOS)" and "macOS toolchain" sections before changing the app.
The ones most relevant here:

- **`@Environment` in separately hosted views.** The app passes the trip binding and `TripUIState`
  explicitly to the toolbar, inspector, sheets and context menus. Keep it that way.
- **Bindings that write back unchanged values** cause update loops and, here, spurious undo steps.
  Use `guarded()`.
- **Name clashes.** SwiftUI has `Group`, `Section`, `Label`, `Material`, `Axis` and `Gauge`;
  RealityKit has `Entity`, `Material` and `Transform`. The core's layout pose type is `RestPose` and
  the gauge is `WeightGauge` for that reason.
- **Public initialisers.** Public structs in the core that the app creates need an explicit `public init`.
- **`.offset` doesn't move hit-testing.** The weigh-in gauge is drawn in a `Canvas`, not with offsets.
- **Type-checker timeouts.** Give intermediate values in geometry maths an explicit type (`let tanV: Float = …`).
- **`ForEach($array)` with deletable rows** can crash when a row's binding outlives its index. Lists
  with remove buttons use `elementBinding(_:id:)`, which looks the element up by ID.
- **`@State` initial values are evaluated on every view update.** `SceneController` creates its
  entities lazily for that reason.

## 5. Cursed knowledge from this project

Reports for the shared document are written to `cursed-knowledge-reports/` in this repo, following
[WRITING-REPORTS.md](https://github.com/qdvc-apps/qdvc-cursed-knowledge/blob/main/docs/WRITING-REPORTS.md),
and then filed in the Cursed Knowledge repo's `reports/inbox/`.
