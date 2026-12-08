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
the viewer. The **flatlay** groups objects ("knolling", biggest first, bags first) into clusters. Each
cluster stands on a grey platform (`platformHeight`, so placements carry a `y`), with its label along
the front edge, nearest the viewer, where nothing can hide it. Level 1 bags stand upright as in the
packed view, except suitcases, which lie open (`RestPose.open`: lid beside the base, so the footprint
is twice the width and the height is half the depth). The **packed** view stands the Level 1 bags in a
row (suitcases closed), with what's worn and what's not packed yet in front of them. With a bag open,
it shows the bag on the left (a suitcase open) and its direct contents on a platform, with organisers
closed and drop zones for "Take out" and "Move to <parent>".

`SceneController` turns a layout into RealityKit entities. It keeps one entity per object (named
`obj:<uuid>`) and moves it with an animation when the layout changes. It rebuilds an entity only when
its look changes (kind, options, stack size, pose, AirTag badge). The platforms and labels
(`generateText`, laid flat) are rebuilt when the regions change. The camera is a `PerspectiveCamera`
entity, framed from the layout's bounds, the view's aspect ratio and the pitch (about 53° angled, 82°
straight down), plus the user's zoom and pan.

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

These meshes use a `PhysicallyBasedMaterial` with `faceCulling = .none` (`Builder.soft`), and
`MeshKit` sets normals explicitly, so a triangle wound the wrong way still shows. When changing a
model, keep its catalogue size (`ObjectKind` in the core) in step: the layout uses it for the
footprint.

Input uses SwiftUI's entity-targeted gestures (`targetedToAnyEntity()`), so every object and the floor have an `InputTargetComponent` and collision shapes. A drag on an object
moves it across the table (`unproject(_:from:to:ontoPlane:)` with the plane y = 0), highlights the drop
target, and on release asks the core where it landed (`LayoutEngine.dropTarget`). A drag on the floor
pans. A pinch zooms.

This file and `ModelFactory.swift` don't import SwiftUI, because SwiftUI's `Material` would clash with
RealityKit's.

### 1.5 Table colours and the item picker

`TableTheme` holds each table colour's light and dark palette: table, platforms, labels, drop zones,
selection and drop highlights. It's stored with `@AppStorage("tableTheme")`, so every window and the
View menu share it. `TripSceneView` passes the palette for the current appearance to the scene, which
recolours the floor and rebuilds the platforms and labels when it changes.

The Add Items picker (`AddItemSheet`) shows a picture of each kind, drawn by `ThumbnailRenderer`:
an offscreen `RealityRenderer` (macOS 15) renders the model into a 256 px `.bgra8Unorm_srgb` Metal
texture against the theme's platform colour, and Core Image turns it into a `CGImage`. Thumbnails are
cached per kind and background, rendered one at a time, and the kind's SF Symbol stands in if
rendering fails. Search uses `ObjectKind.matches`, which also checks each kind's `searchTerms`.

### 1.5 First things to check on a Mac

The app was written without a Mac or a compiler. If something is off in 3D, check these first:

1. **The camera.** RealityView's virtual camera should render from the `PerspectiveCamera` entity
   (Apple's documentation: "You can add a perspective camera anywhere in your scene to control the
   point of view"). If the view seems fixed or wrongly framed, that's the place to look.
2. **Clicks and drags in 3D.** They need `InputTargetComponent` plus collision on the entity or an
   ancestor. `generateCollisionShapes(recursive:)` runs after each model is built.
3. **Text labels** lie flat by turning −90° about x. If they read upside down or mirrored, flip the
   angle in `SceneController.label`.
4. **Custom meshes** (`MeshKit`): if a shape looks inside out or too dark, check the normals in
   `extrude`, `tube` or `lathe`.
5. **Item picker thumbnails**: if they look too dark or washed out, the texture's colour space is the
   suspect (`ThumbnailRenderer.render`: try `.bgra8Unorm` with `CGColorSpace.sRGB`). If they stay as
   symbols, rendering threw; the first error stops further attempts.

## 2. App icon

`tools/make_icon.py` writes `Resources/AppIcon.svg` and `Resources/AppIcon.icns` (needs
`rsvg-convert`). `--preview` also writes `build/icon-preview.png` and `build/icon-sizes.png` (the icon
at 512, 128, 32 and 16 px; needs Pillow). The design is a soft, rounded isometric suitcase in pastel
sky blue with stickers, a luggage tag and a passport, on a peach-to-pink tile in the "Sherbet"
palette, with Apple's template geometry, matching the other QDVC apps. The four drafts it was chosen
from are in `design/icon-options/icon-options.png`.

The suitcase is drawn in isometric projection. Its rounded outline is the convex hull of the projected
corner spheres of a box with rounded edges. The projection is a scaled orthographic one, so each
sphere becomes a circle of radius `r × √1.5`. Each flat face is a rounded rectangle drawn in its own
plane through an SVG `matrix(…)`. To change the shape, change `W, D, H, R`; the drawing re-centres
itself.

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
