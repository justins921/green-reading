//
//  GreenData.swift
//  GreenReader
//
//  Decodes a `green-heightmap-v1` file and provides the geometry / slope
//  helpers the renderer and readout code build on. The core math
//  (elevation indexing, central-difference slope) is carried over verbatim
//  from the proven starter and must not change.
//

import Foundation
import simd

/// One digitized green surface (`green-heightmap-v1`).
struct GreenData: Decodable {
    let format: String
    let course: String
    let hole: Int
    let gridWidth: Int
    let gridHeight: Int
    let cellSizeMeters: Float
    let elevationsMeters: [Float]
    let mask: [Int]
    let stats: Stats?

    struct Stats: Decodable {
        let minElevM: Float?
        let maxElevM: Float?
        let assumedGridSquareYds: Float?
        let source: String?
        let lidarCorrected: LidarCorrection?

        struct LidarCorrection: Decodable {
            let tiltScale: Float?
            let lidarTiltPct: Float?
        }
    }

    // MARK: - Loading

    /// Load a bundled resource, e.g. `westhaven-hole-7`.
    static func load(named name: String) -> GreenData? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(GreenData.self, from: data)
    }

    // MARK: - Raw sampling (from starter)

    func elev(_ x: Int, _ y: Int) -> Float { elevationsMeters[y * gridWidth + x] }
    func inGreen(_ x: Int, _ y: Int) -> Bool { mask[y * gridWidth + x] == 1 }

    // MARK: - Derived metrics

    var widthMeters: Float { Float(gridWidth) * cellSizeMeters }
    var depthMeters: Float { Float(gridHeight) * cellSizeMeters }
    var widthYards: Float { widthMeters * 1.09361 }
    var depthYards: Float { depthMeters * 1.09361 }

    /// Total vertical relief across the putting surface (masked cells only).
    var reliefMeters: Float {
        var lo = Float.greatestFiniteMagnitude
        var hi = -Float.greatestFiniteMagnitude
        for y in 0..<gridHeight {
            for x in 0..<gridWidth where inGreen(x, y) {
                let e = elev(x, y)
                lo = min(lo, e); hi = max(hi, e)
            }
        }
        guard hi > lo else { return 0 }
        return hi - lo
    }

    var reliefInches: Float { reliefMeters * 39.3701 }

    // MARK: - Grid <-> local coordinate mapping
    //
    // Local mesh space (RealityKit, pre-scale), matching the starter:
    //   px = x*cell - W*cell/2 ,  pz = y*cell - H*cell/2 ,  py = elev
    // Center of the mesh is the local origin.

    func localX(_ x: Int) -> Float { Float(x) * cellSizeMeters - widthMeters / 2 }
    func localZ(_ y: Int) -> Float { Float(y) * cellSizeMeters - depthMeters / 2 }

    /// Local-space surface point for a grid cell (elevation un-exaggerated).
    func localPosition(_ x: Int, _ y: Int) -> SIMD3<Float> {
        [localX(x), elev(x, y), localZ(y)]
    }

    /// Invert the centering math to recover the nearest grid cell from a
    /// point expressed in the green's *local* space (scale already removed
    /// by `Entity.convert`).
    func gridCoord(fromLocal p: SIMD3<Float>) -> (x: Int, y: Int) {
        let fx = (p.x + widthMeters / 2) / cellSizeMeters
        let fz = (p.z + depthMeters / 2) / cellSizeMeters
        let x = min(max(Int(fx.rounded()), 0), gridWidth - 1)
        let y = min(max(Int(fz.rounded()), 0), gridHeight - 1)
        return (x, y)
    }

    /// Nearest masked cell to `(x, y)` — used so a tap just off the surface
    /// still lands on the green. Returns nil if nothing masked is nearby.
    func nearestMasked(to x: Int, _ y: Int, radius: Int = 4) -> (x: Int, y: Int)? {
        if inGreen(x, y) { return (x, y) }
        for r in 1...radius {
            for dy in -r...r {
                for dx in -r...r where abs(dx) == r || abs(dy) == r {
                    let nx = x + dx, ny = y + dy
                    guard nx >= 0, nx < gridWidth, ny >= 0, ny < gridHeight else { continue }
                    if inGreen(nx, ny) { return (nx, ny) }
                }
            }
        }
        return nil
    }

    // MARK: - Slope & fall line (central differences, matches starter)

    /// Signed local gradient (dElev/dX, dElev/dZ) at a cell, honoring the
    /// mask at edges exactly as the starter's `slopePct` does.
    func gradient(_ x: Int, _ y: Int) -> SIMD2<Float> {
        let xl = x > 0 && inGreen(x - 1, y) ? elev(x - 1, y) : elev(x, y)
        let xr = x < gridWidth - 1 && inGreen(x + 1, y) ? elev(x + 1, y) : elev(x, y)
        let yu = y > 0 && inGreen(x, y - 1) ? elev(x, y - 1) : elev(x, y)
        let yd = y < gridHeight - 1 && inGreen(x, y + 1) ? elev(x, y + 1) : elev(x, y)
        let dx = (xr - xl) / (2 * cellSizeMeters)
        let dz = (yd - yu) / (2 * cellSizeMeters)
        return [dx, dz]
    }

    /// Slope percentage at a cell (‖gradient‖ × 100).
    func slopePercent(_ x: Int, _ y: Int) -> Float {
        let g = gradient(x, y)
        return sqrt(g.x * g.x + g.y * g.y) * 100
    }

    /// Downhill unit direction in the local XZ plane (−gradient).
    func fallLine(_ x: Int, _ y: Int) -> SIMD2<Float> {
        let g = gradient(x, y)
        let v = SIMD2<Float>(-g.x, -g.y)
        let m = sqrt(v.x * v.x + v.y * v.y)
        return m > 1e-6 ? v / m : [0, 0]
    }

    // MARK: - Mask repair
    //
    // The GHIN extraction leaves the surface pockmarked: a regular lattice of
    // unmasked cells plus some larger enclosed voids, all carrying a sentinel
    // elevation well below the green. Rendered raw, that's a moth-eaten surface
    // full of holes. `cleaned()` fills the interior (never removing an
    // originally-masked cell) and inpaints the filled cells' elevations from
    // their masked neighbors so the surface reads solid and smooth.

    func cleaned() -> GreenData {
        let W = gridWidth, H = gridHeight, n = W * H
        var mask = self.mask

        @inline(__always) func at(_ m: [Int], _ x: Int, _ y: Int) -> Int {
            (x >= 0 && x < W && y >= 0 && y < H) ? m[y * W + x] : 0
        }

        // 1. Majority fill to stability: an unmasked cell with ≥5 of its 8
        //    neighbors masked becomes masked. Fills the lattice/thin channels.
        var changed = true, passes = 0
        while changed && passes < 60 {
            changed = false; passes += 1
            var next = mask
            for y in 0..<H {
                for x in 0..<W where mask[y * W + x] == 0 {
                    var c = 0
                    for dy in -1...1 {
                        for dx in -1...1 where dx != 0 || dy != 0 { c += at(mask, x + dx, y + dy) }
                    }
                    if c >= 5 { next[y * W + x] = 1; changed = true }
                }
            }
            mask = next
        }

        // 2. Fill enclosed voids: flood "outside" from the border through
        //    unmasked cells; any unmasked cell never reached is interior.
        var exterior = [Bool](repeating: false, count: n)
        var stack: [Int] = []
        @inline(__always) func seed(_ x: Int, _ y: Int) {
            let i = y * W + x
            if mask[i] == 0 && !exterior[i] { exterior[i] = true; stack.append(i) }
        }
        for x in 0..<W { seed(x, 0); seed(x, H - 1) }
        for y in 0..<H { seed(0, y); seed(W - 1, y) }
        while let i = stack.popLast() {
            let x = i % W, y = i / W
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let nx = x + dx, ny = y + dy
                guard nx >= 0, nx < W, ny >= 0, ny < H else { continue }
                let j = ny * W + nx
                if mask[j] == 0 && !exterior[j] { exterior[j] = true; stack.append(j) }
            }
        }
        for i in 0..<n where mask[i] == 0 && !exterior[i] { mask[i] = 1 }

        // 3. Inpaint elevations for newly-filled cells: BFS diffusion outward
        //    from the originally-masked region (one ring of averaging per pass).
        var elev = elevationsMeters
        var known = self.mask.map { $0 == 1 }
        var remaining = (0..<n).filter { mask[$0] == 1 && !known[$0] }
        var diffusePass = 0
        while !remaining.isEmpty && diffusePass < 300 {
            diffusePass += 1
            var still: [Int] = []
            var resolved: [(Int, Float)] = []
            for i in remaining {
                let x = i % W, y = i / W
                var sum: Float = 0; var cnt = 0
                for dy in -1...1 {
                    for dx in -1...1 where dx != 0 || dy != 0 {
                        let nx = x + dx, ny = y + dy
                        if nx >= 0, nx < W, ny >= 0, ny < H, known[ny * W + nx] {
                            sum += elev[ny * W + nx]; cnt += 1
                        }
                    }
                }
                if cnt > 0 { resolved.append((i, sum / Float(cnt))) } else { still.append(i) }
            }
            if resolved.isEmpty { break }   // no progress; leave the rest as-is
            for (i, v) in resolved { elev[i] = v; known[i] = true }
            remaining = still
        }

        return GreenData(format: format, course: course, hole: hole,
                         gridWidth: W, gridHeight: H, cellSizeMeters: cellSizeMeters,
                         elevationsMeters: elev, mask: mask, stats: stats)
    }
}
