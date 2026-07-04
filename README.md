# Green Reader — visionOS

Render any of the 18 Westhaven greens at **true scale on your floor** in
passthrough, walk around it, drop a ball and pin, and read the break. A
practice/study tool for AimPoint green reading — not an on-course aid.

- visionOS 2+, SwiftUI + RealityKit, **no external packages**, nothing fetched
  from a network.
- Mesh + slope-texture math is the proven starter's, unchanged. Vertical
  exaggeration is applied as a Y-scale (instant slider, never rebuilds the
  mesh) and the slope colors are always computed from **true** elevations.

## Open it (the whole setup)

There's a ready-to-open Xcode project — you do **not** create one from a
template. The project uses an Xcode 16 *file-system–synchronized group*, so
every source file and every JSON you drop in the folder is compiled
automatically. No target-membership checkboxes.

1. **Add the data.** Copy `westhaven-hole-1.json … westhaven-hole-18.json`
   into `GreenReader/GreenReader/Resources/`. (Any subfolder under
   `GreenReader/GreenReader/` works — they land flat in the bundle. The app
   loads them by name, so the filenames must be exactly as above.)
2. **Open** `GreenReader/GreenReader.xcodeproj` in **Xcode 16+**.
3. **Simulator:** pick the *Apple Vision Pro* simulator and press ⌘R.
   Because the Simulator can't detect a real floor plane, turn **Anchor to
   floor** *off* in the launcher (it uses a fixed anchor 2.2 m ahead instead).
4. **Device:** select your Vision Pro (same network / paired), set your team
   under *Signing & Capabilities* → *Automatically manage signing* (change the
   bundle id `com.westhaven.GreenReader` if that team needs a unique one), then
   ⌘R. Keep **Anchor to floor** *on* — stand in a clear ~7 × 8 m space and look
   at the floor so the plane is detected.

That's the entire manual setup. If you'd rather not track the bundle id / team
in the shared project, set them once — Xcode stores your team in
`xcuserdata`, which is git-ignored.

<details>
<summary><b>Fallback:</b> if the bundled <code>.xcodeproj</code> won't open in your Xcode</summary>

The project is a plain, hand-written Xcode 16 project (file-system–synchronized
group, `objectVersion = 77`). If your Xcode can't open it, recreate it in two
minutes:

1. **File → New → Project… → visionOS → App.** Product name `GreenReader`,
   Initial Scene **Window**, no tests. Set **Minimum Deployments = visionOS 2.0**.
2. Delete the template's `ContentApp.swift` / `ContentView.swift`.
3. Drag the whole `GreenReader/GreenReader/` folder (the Swift files, `Model/`,
   `Rendering/`, `Scene/`, `Views/`, `Resources/`, `Assets.xcassets`) into the
   project navigator, **Copy items if needed**, **Create groups**, target
   *GreenReader* checked.
4. Build. Everything is standard SwiftUI + RealityKit — no packages, no config.
</details>

## Using it

**Launcher window**
- **Hole** picker (1–18) with size and total relief.
- **Scale:** *1:1 (Floor)* — true size, default exaggeration 1.0, sits on the
  floor; or *Tabletop* — ~1 m wide, floating ~0.9 m up, default exaggeration
  2.5. Switching updates the live scene without closing the space.
- **Vertical exaggeration** slider (1–4×), works in both scales.
- **Overlays:** whole-green fall-line arrows, 1-inch contour lines, and a
  *Reset ball & pin*.
- **Anchor to floor** toggle (turn off for the Simulator).
- **Slope legend** matching the GolfLogix bands.

**In the immersive space**
- Walk around/through the green in passthrough; it stays floor-locked.
- **Tap the green:** 1st tap drops the **pin** (flag), 2nd drops the **ball**,
  further taps move the ball. **Long-press** the green to reset both.
- A **readout panel** floats above the ball: slope % (your AimPoint input),
  the downhill fall-line direction (plus a 3D arrow at the ball), ball→pin
  distance in feet, and elevation change in inches (+ = uphill putt).

## How it's laid out

```
GreenReader/GreenReader/
  GreenReaderApp.swift          @main: launcher window + mixed ImmersiveSpace
  Model/
    GreenData.swift             decode + geometry/slope/fall-line helpers (starter math)
    HoleCatalog.swift           loads/caches 18 holes; synthetic fallback if a file is missing
    AppModel.swift              @Observable state, ScaleMode, PuttRead, persistence
  Rendering/
    SlopeColor.swift            GolfLogix legend (single source of truth)
    GreenBuilder.swift          MeshResource + slope/contour TextureResource + tappable ModelEntity
  Scene/
    Markers.swift               ball / pin / arrow factory
    GreenSceneController.swift  owns the RealityKit graph; scale, exaggeration, taps, reads
  Views/
    LauncherView.swift          the control window
    ImmersiveView.swift         RealityView + tap/long-press gestures + readout attachment
    ReadoutView.swift           the floating panel
  Resources/                    ← drop the 18 JSONs here
  Assets.xcassets/
docs/green-heightmap-v1.md      data format spec
```

## Notes / design choices

- **Per-hole caching:** each hole's `ModelEntity` (mesh + collider + texture)
  is built once and reused, so switching holes is instant after first view.
- **Exaggeration = Y-scale.** The mesh is built at true elevation; the green
  entity's transform carries `scale = [s, s·exagg, s]`. Markers are children
  of the green and counter-scale by the inverse so they stay natural-size in
  both scales, with no shear (the Y-only scale never interacts with the
  yaw-only arrow rotations).
- **Taps** use a static-mesh collider so hits land exactly on the surface; the
  world hit is converted into the green's local space and inverted to a grid
  cell, independent of the current display scale.
- **Simulator fallback:** any hole whose JSON isn't bundled yet renders a
  labeled sample dome so the app always runs.
