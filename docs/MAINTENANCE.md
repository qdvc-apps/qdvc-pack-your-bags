# Maintenance

The app itself is built in step 2 of the roadmap. Until then, this file covers the app icon and the
traps from the [QDVC Cursed Knowledge](https://github.com/qdvc-apps/qdvc-cursed-knowledge) document
that this app is most likely to meet.

## 1. App icon

`tools/make_icon.py` writes `Resources/AppIcon.svg` and `Resources/AppIcon.icns` (needs
`rsvg-convert`). `--preview` also writes `build/icon-preview.png` and `build/icon-sizes.png` (the icon
at 512, 128, 32 and 16 px; needs Pillow). The design is a soft, rounded isometric suitcase in pastel
sky blue with stickers, a luggage tag and a passport, on a peach-to-pink tile in the "Sherbet"
palette, with Apple's template geometry, matching the other QDVC apps. The four drafts it was chosen
from are in `design/icon-options/icon-options.png`.

The suitcase is drawn in isometric projection. Its rounded outline is the convex hull of the projected
corner spheres of a box with rounded edges (the projection is a scaled orthographic one, so each sphere
becomes a circle of radius `r × √1.5`). Each flat face is a rounded rectangle drawn in its own plane
through an SVG `matrix(…)`. To change the shape, change `W, D, H, R`; the drawing re-centres itself.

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

Finder caches icons. The build script's `--install` will touch the installed app so that Finder
picks up a new icon. If an old one lingers, run `killall Finder Dock`.

## 2. Traps to avoid (from the Cursed Knowledge document)

Read the "Swift, SwiftUI and AppKit (macOS)" and "macOS toolchain" sections before changing the app.
The ones most relevant here:

- **Toolchain.** Build with full Xcode. From Xcode 27, `@State` is a macro whose plugin ships only
  with Xcode. Use the shared QDVC `build-app.sh` toolchain block, and keep it in step with the other
  apps.
- **Liquid Glass.** `swift build` records the deployment target as the SDK version, so the build
  script rewrites it with `vtool` before signing.
- **`@Environment` in separately hosted views.** Don't read the document model through
  `@Environment` in toolbar items, popovers, inspectors or `Table` cells. Pass it explicitly.
- **Bindings that write back unchanged values** cause update loops. Bind AppKit-backed controls
  through an equality-guarded helper. The 3D view must not write selection or camera state back on
  every frame.
- **Name clashes.** SwiftUI has `Group`, `Section`, `Label` and `Material`, RealityKit has `Scene`,
  `Entity`, `Material` and `Transform`, and Foundation has `Measurement` and `Unit`. Name the app's
  own types so they can't clash, such as `Trip`, `PackObject`, `ObjectKind`, `BagAllowance` and
  `WeighIn`.
- **Public initialisers.** Public structs in the core module need an explicit `public init`.
- **`.offset` doesn't move hit-testing.** In the 2D weigh-in gauge or any custom control, lay pieces
  out with layout, or give the container an explicit frame and `contentShape`.
- **Type-checker timeouts.** Give intermediate values in modifier chains and geometry maths an
  explicit type (`let fade: CGFloat = …`). The 3D layout code is full of this kind of arithmetic.
- **`import Combine`** in any file that stores a Combine type, such as a timer publisher.
- **Collecting errors:** `scripts/build-app.sh 2>&1 | grep -E "error:" | sort -u`.

## 3. Cursed knowledge from this project

Reports for the shared document are written to `cursed-knowledge-reports/` in this repo, following
[WRITING-REPORTS.md](https://github.com/qdvc-apps/qdvc-cursed-knowledge/blob/main/docs/WRITING-REPORTS.md),
and then filed in the Cursed Knowledge repo's `reports/inbox/`.
