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
        positions.reserveCapacity(W * H)
        uvs.reserveCapacity(W * H)
        for y in 0..<H {
            for x in 0..<W {
                positions.append([g.localX(x), g.elev(x, y), g.localZ(y)])
                uvs.append([Float(x) / Float(W - 1), Float(y) / Float(H - 1)])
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

    /// Slope-% heat map, one texel per grid cell (starter math).
    static func slopeTexture(from g: GreenData, contours: Bool = false) throws -> TextureResource {
        let W = g.gridWidth, H = g.gridHeight
        var pixels = [UInt8](repeating: 0, count: W * H * 4)

        for y in 0..<H {
            for x in 0..<W {
                let i = (y * W + x) * 4
                guard g.inGreen(x, y) else {
                    (pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3]) = (30, 30, 30, 255)
                    continue
                }
                var (r, gg, b) = SlopeColor.rgb(for: g.slopePercent(x, y))
                if contours, isContourTexel(g, x, y) {
                    // Darken iso-elevation crossings into thin contour lines.
                    r = UInt8(Float(r) * 0.35); gg = UInt8(Float(gg) * 0.35); b = UInt8(Float(b) * 0.35)
                }
                pixels[i] = r; pixels[i + 1] = gg; pixels[i + 2] = b; pixels[i + 3] = 255
            }
        }

        let ctx = CGContext(data: &pixels, width: W, height: H,
                            bitsPerComponent: 8, bytesPerRow: W * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let image = ctx.makeImage()!
        return try TextureResource(image: image, options: .init(semantic: .color))
    }

    /// True when a texel sits on a 1-inch iso-elevation crossing — detected by
    /// a change in the "inch band" versus the up/left neighbors.
    private static func isContourTexel(_ g: GreenData, _ x: Int, _ y: Int) -> Bool {
        let inch: Float = 0.0254
        let band = Int((g.elev(x, y) / inch).rounded(.down))
        if x > 0, g.inGreen(x - 1, y), Int((g.elev(x - 1, y) / inch).rounded(.down)) != band { return true }
        if y > 0, g.inGreen(x, y - 1), Int((g.elev(x, y - 1) / inch).rounded(.down)) != band { return true }
        return false
    }

    // MARK: - Model entity

    static func makeModel(from g: GreenData) -> ModelEntity {
        let meshResource = (try? mesh(from: g)) ?? .generateBox(size: 0.01)

        var material = PhysicallyBasedMaterial()
        if let tex = try? slopeTexture(from: g) {
            material.baseColor = .init(texture: .init(tex))
        }
        material.roughness = 0.9
        material.metallic = 0.0

        let entity = ModelEntity(mesh: meshResource, materials: [material])
        entity.name = "green-\(g.course)-\(g.hole)"
        entity.components.set(GreenSurfaceTag())
        entity.components.set(InputTargetComponent())
        // Collision (needed for taps) is attached separately via
        // `staticMeshShape` because that generator is async on this SDK.
        return entity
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
