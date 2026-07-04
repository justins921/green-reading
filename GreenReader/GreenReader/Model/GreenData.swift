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
}
