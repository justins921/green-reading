//
//  HoleCatalog.swift
//  GreenReader
//
//  Owns the list of 18 Westhaven holes, loads each `GreenData` on demand,
//  and caches it. If a bundle file is missing (e.g. running the simulator
//  before the JSONs are added) it falls back to a clearly-synthetic dome so
//  the app still runs — those holes are flagged `isSynthetic`.
//

import Foundation
import simd

@MainActor
final class HoleCatalog {
    static let shared = HoleCatalog()

    static let holeNumbers = Array(1...18)

    private var cache: [Int: GreenData] = [:]
    private var synthetic: Set<Int> = []

    private init() {}

    static func resourceName(for hole: Int) -> String { "westhaven-hole-\(hole)" }

    func green(for hole: Int) -> GreenData {
        if let cached = cache[hole] { return cached }
        let raw = GreenData.load(named: Self.resourceName(for: hole)) ?? {
            synthetic.insert(hole)
            return Self.syntheticGreen(hole: hole)
        }()
        // Repair extraction holes once, then cache the solid surface.
        let data = raw.cleaned()
        cache[hole] = data
        return data
    }

    func isSynthetic(_ hole: Int) -> Bool { synthetic.contains(hole) }

    /// Lightweight header for the launcher list without forcing a full decode
    /// to stay cheap — we just load (and cache) the green and read metrics.
    func summary(for hole: Int) -> HoleSummary {
        let g = green(for: hole)
        return HoleSummary(hole: hole,
                           widthYards: g.widthYards,
                           depthYards: g.depthYards,
                           reliefInches: g.reliefInches,
                           synthetic: isSynthetic(hole))
    }

    // MARK: - Synthetic fallback

    private static func syntheticGreen(hole: Int) -> GreenData {
        let w = 100, h = 90
        let cell: Float = 0.209
        var elev = [Float](repeating: 0, count: w * h)
        var mask = [Int](repeating: 0, count: w * h)
        let cx = Float(w) / 2, cy = Float(h) / 2
        let rx = Float(w) * 0.42, ry = Float(h) * 0.42
        // A gentle tilted dome so slope colors and fall lines have something
        // to show. Seeded off the hole number so holes differ a little.
        let tilt = 0.004 + 0.001 * Float(hole % 5)
        for y in 0..<h {
            for x in 0..<w {
                let nx = (Float(x) - cx) / rx
                let ny = (Float(y) - cy) / ry
                let d = nx * nx + ny * ny
                guard d <= 1 else { continue }
                mask[y * w + x] = 1
                let dome = 0.28 * (1 - d)
                let plane = tilt * Float(x) + tilt * 0.6 * Float(y)
                elev[y * w + x] = dome + plane
            }
        }
        let lo = elev.enumerated().filter { mask[$0.offset] == 1 }.map(\.element).min() ?? 0
        for i in elev.indices where mask[i] == 1 { elev[i] -= lo }
        return GreenData(format: "green-heightmap-v1",
                         course: "Westhaven (sample)",
                         hole: hole,
                         gridWidth: w,
                         gridHeight: h,
                         cellSizeMeters: cell,
                         elevationsMeters: elev,
                         mask: mask,
                         stats: nil)
    }
}

struct HoleSummary: Identifiable {
    var id: Int { hole }
    let hole: Int
    let widthYards: Float
    let depthYards: Float
    let reliefInches: Float
    let synthetic: Bool
}
