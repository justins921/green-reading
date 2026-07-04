//
//  GreenBuilder.swift
//  GreenReader
//
//  Turns a `GreenData` into a textured, tappable `ModelEntity`. Mesh and
//  slope-texture math come straight from the proven starter. Two changes
//  from the starter, both deliberate:
//
//   * Vertical exaggeration is NOT baked into the mesh. The mesh is built at
//     true elevation and exaggeration is applied later via the entity's Y
//     scale, so the slider is instant and never rebuilds geometry.
//   * A static-mesh collider + InputTargetComponent are attached so taps land
//     exactly on the surface.
//

import RealityKit
import CoreGraphics
import simd

/// Marks the putting-surface entity so gestures can target it.
struct GreenSurfaceTag: Component {}

enum GreenBuilder {

    // MARK: - Mesh

    static func mesh(from g: GreenData) throws -> MeshResource {
        let W = g.gridWidth, H = g.gridHeight

        var positions: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var normals: [SIMD3<Float>] = []
        positions.reserveCapacity(W * H)
        uvs.reserveCapacity(W * H)
        normals.reserveCapacity(W * H)
        for y in 0..<H {
            for x in 0..<W {
                positions.append([g.localX(x), g.elev(x, y), g.localZ(y)])
                uvs.append([Float(x) / Float(W - 1), Float(y) / Float(H - 1)])
                // Analytic height-field normal (smooth shading). Built at
                // exaggeration 1; RealityKit re-derives it under the entity's
                // Y-scale so the lit relief tracks the slider.
                let grad = g.gradient(x, y)                // (dE/dx, dE/dz)
                normals.append(normalize(SIMD3<Float>(-grad.x, 1, -grad.y)))
            }
        }

        var indices: [UInt32] = []
        for y in 0..<(H - 1) {
            for x in 0..<(W - 1) {
                guard g.inGreen(x, y), g.inGreen(x + 1, y),
                      g.inGreen(x, y + 1), g.inGreen(x + 1, y + 1) else { continue }
                let i0 = UInt32(y * W + x)
                let i1 = UInt32(y * W + x + 1)
                let i2 = UInt32((y + 1) * W + x)
                let i3 = UInt32((y + 1) * W + x + 1)
                indices.append(contentsOf: [i0, i2, i1, i1, i2, i3])
            }
        }

        var desc = MeshDescriptor(name: "green-\(g.hole)")
        desc.positions = MeshBuffer(positions)
        desc.textureCoordinates = MeshBuffer(uvs)
        desc.normals = MeshBuffer(normals)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }

    /// Positions + UInt16 face indices for a static-mesh collider. Vertex
    /// counts here (≤ ~12k) stay well under UInt16, so this is safe.
    private static func collisionGeometry(from g: GreenData) -> (positions: [SIMD3<Float>], faces: [UInt16]) {
        let W = g.gridWidth, H = g.gridHeight
        var positions: [SIMD3<Float>] = []
        positions.reserveCapacity(W * H)
        for y in 0..<H {
            for x in 0..<W { positions.append([g.localX(x), g.elev(x, y), g.localZ(y)]) }
        }
        var faces: [UInt16] = []
        for y in 0..<(H - 1) {
            for x in 0..<(W - 1) {
                guard g.inGreen(x, y), g.inGreen(x + 1, y),
                      g.inGreen(x, y + 1), g.inGreen(x + 1, y + 1) else { continue }
                let i0 = UInt16(y * W + x)
                let i1 = UInt16(y * W + x + 1)
                let i2 = UInt16((y + 1) * W + x)
                let i3 = UInt16((y + 1) * W + x + 1)
                faces.append(contentsOf: [i0, i2, i1, i1, i2, i3])
            }
        }
        return (positions, faces)
    }

    // MARK: - Textures

    /// Texture for the requested surface style, supersampled `ss`× per grid
    /// cell so slope bands and contour lines read as smooth curves instead of
    /// blocky squares. Elevation and slope are bilinearly interpolated; a texel
    /// is only "inside" when the grid cell that contains it is fully masked, so
    /// the texture footprint matches the rendered mesh exactly.
    static func surfaceTexture(from g: GreenData,
                               style: SurfaceStyle,
                               contours: Bool,
                               ss: Int = 4) throws -> TextureResource {
        let W = g.gridWidth, H = g.gridHeight
        let oW = max((W - 1) * ss, 2), oH = max((H - 1) * ss, 2)
        let inch: Float = 0.0254
        var pixels = [UInt8](repeating: 0, count: oW * oH * 4)

        for ty in 0..<oH {
            let gy = Float(ty) / Float(oH - 1) * Float(H - 1)
            let y0 = min(max(Int(gy.rounded(.down)), 0), H - 2); let fy = gy - Float(y0)
            for tx in 0..<oW {
                let gx = Float(tx) / Float(oW - 1) * Float(W - 1)
                let x0 = min(max(Int(gx.rounded(.down)), 0), W - 2); let fx = gx - Float(x0)
                let i = (ty * oW + tx) * 4

                guard g.inGreen(x0, y0), g.inGreen(x0 + 1, y0),
                      g.inGreen(x0, y0 + 1), g.inGreen(x0 + 1, y0 + 1) else {
                    (pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3]) = (24, 26, 24, 255)
                    continue
                }

                func bilerp(_ f: (Int, Int) -> Float) -> Float {
                    let a = f(x0, y0) * (1 - fx) + f(x0 + 1, y0) * fx
                    let b = f(x0, y0 + 1) * (1 - fx) + f(x0 + 1, y0 + 1) * fx
                    return a * (1 - fy) + b * fy
                }
                let slope = bilerp { g.slopePercent($0, $1) }
                let elevM = bilerp { g.elev($0, $1) }

                var r: UInt8, gg: UInt8, b: UInt8
                switch style {
                case .slope:
                    (r, gg, b) = SlopeColor.rgb(for: slope)
                case .grass:
                    (r, gg, b) = grassColor(atX: tx, y: ty, elevM: elevM)
                }

                // Contour lines: darken where we're within a thin elevation band
                // of an inch crossing (thickness ∝ 1/slope, i.e. true isolines).
                let alwaysContour = (style == .grass)
                if contours || alwaysContour {
                    let f = elevM / inch
                    let dist = abs(f - f.rounded())          // 0 at a crossing
                    let halfWidth = min(0.12, 0.02 + slope * 0.02)
                    if dist < halfWidth {
                        let k: Float = style == .grass ? 0.55 : 0.32
                        r = UInt8(Float(r) * k); gg = UInt8(Float(gg) * k); b = UInt8(Float(b) * k)
                    }
                }
                pixels[i] = r; pixels[i + 1] = gg; pixels[i + 2] = b; pixels[i + 3] = 255
            }
        }

        let ctx = CGContext(data: &pixels, width: oW, height: oH,
                            bitsPerComponent: 8, bytesPerRow: oW * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let image = ctx.makeImage()!
        return try TextureResource(image: image, options: .init(semantic: .color))
    }

    /// Mottled bent-grass green, keyed off a cheap positional hash plus a faint
    /// elevation shading so undulations read even before lighting.
    private static func grassColor(atX x: Int, y: Int, elevM: Float) -> (UInt8, UInt8, UInt8) {
        var h = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263)
        h = (h ^ (h >> 13)) &* 1_274_126_177
        let n = Float(h & 0xFFFF) / 65535.0 - 0.5          // −0.5…0.5
        let shade = 1.0 + elevM * 0.12                     // subtle height tint
        func c(_ base: Float) -> UInt8 {
            UInt8(min(max((base + n * 16) * shade, 0), 255))
        }
        return (c(78), c(120), c(58))
    }

    // MARK: - Model entity

    static func makeModel(from g: GreenData) -> ModelEntity {
        let meshResource = (try? mesh(from: g)) ?? .generateBox(size: 0.01)
        let entity = ModelEntity(mesh: meshResource, materials: [material(for: g, style: .slope, contours: false)])
        entity.name = "green-\(g.course)-\(g.hole)"
        entity.components.set(GreenSurfaceTag())
        entity.components.set(InputTargetComponent())
        entity.components.set(GroundingShadowComponent(castsShadow: true))
        // Collision (needed for taps) is attached separately via
        // `staticMeshShape` because that generator is async on this SDK.
        return entity
    }

    /// Build the surface material for a given style. Grass reads as real turf;
    /// slope keeps the flat, legible heat map. Both light off the smooth normals.
    static func material(for g: GreenData, style: SurfaceStyle, contours: Bool) -> RealityKit.Material {
        var m = PhysicallyBasedMaterial()
        if let tex = try? surfaceTexture(from: g, style: style, contours: contours) {
            m.baseColor = .init(texture: .init(tex))
        }
        m.roughness = 0.85
        if style == .grass { m.roughness = 0.98 }
        m.metallic = 0.0
        return m
    }

    /// The exact surface collider, matching the rendered (masked) triangles.
    /// `generateStaticMesh` is `async throws` on visionOS 2+, so callers await
    /// this and set the `CollisionComponent` when it resolves.
    static func staticMeshShape(from g: GreenData) async throws -> ShapeResource? {
        let geo = collisionGeometry(from: g)
        guard !geo.faces.isEmpty else { return nil }
        return try await ShapeResource.generateStaticMesh(positions: geo.positions,
                                                          faceIndices: geo.faces)
    }
}
