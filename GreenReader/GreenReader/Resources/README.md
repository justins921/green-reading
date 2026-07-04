# Drop the 18 green data files here

Put `westhaven-hole-1.json` … `westhaven-hole-18.json` in this folder.

Because the Xcode project uses a **file-system–synchronized group**, any file
you add under the `GreenReader/` source folder (including this `Resources/`
subfolder) is automatically compiled into the app bundle — no "Add Files…"
step, no target-membership checkbox to tick. Just copy the JSONs in and build.

Each file must match the `green-heightmap-v1` spec (see
`../../../docs/green-heightmap-v1.md`). The app loads them by name via
`Bundle.main.url(forResource: "westhaven-hole-N", withExtension: "json")`.

Until a given hole's file is present, the app renders a clearly-labeled
**sample** dome for that hole so it still runs in the Simulator.
