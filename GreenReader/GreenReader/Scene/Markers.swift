//
//  Markers.swift
//  GreenReader
//
//  Factory for the ball, pin, and downhill arrows. Every marker is modeled at
//  a fixed real-world "natural" size; the scene counter-scales them so they
//  read the same whether the green is at 1:1 or shrunk to a tabletop.
//

import RealityKit
import UIKit
import simd

enum Markers {

    /// White golf ball. Slightly larger than a real ball (0.0213 m radius) so
    /// it's easy to spot from standing height at 1:1.
    static func makeBall() -> ModelEntity {
        let mesh = MeshResource.generateSphere(radius: 0.028)
        var mat = PhysicallyBasedMaterial()
        mat.baseColor = .init(tint: .white)
        mat.roughness = 0.4
        mat.metallic = 0.0
        let e = ModelEntity(mesh: mesh, materials: [mat])
        e.name = "ball"
        return e
    }

    /// Flag pin: a slim pole with a triangular flag near the top.
    static func makePin() -> ModelEntity {
        let root = ModelEntity()
        root.name = "pin"

        let poleHeight: Float = 0.45
        let pole = ModelEntity(
            mesh: .generateCylinder(height: poleHeight, radius: 0.006),
            materials: [Self.solid(.init(white: 0.85, alpha: 1))])
        pole.position = [0, poleHeight / 2, 0]
        root.addChild(pole)

        let flag = ModelEntity(
            mesh: .generateBox(width: 0.13, height: 0.08, depth: 0.004),
            materials: [Self.solid(.init(red: 0.85, green: 0.15, blue: 0.15, alpha: 1))])
        flag.position = [0.065, poleHeight - 0.06, 0]
        root.addChild(flag)
        return root
    }

    /// Flat 3D arrow lying in the XZ plane, pointing toward local +Z. Yaw it
    /// with `orientation(forFallLine:)` to point downhill. `length` scales the
    /// whole arrow so grid arrows can grow with slope.
    static func makeArrow(length: Float = 0.15,
                          color: SimpleMaterial.Color = .init(white: 0.1, alpha: 1)) -> ModelEntity {
        let root = ModelEntity()
        root.name = "arrow"
        let mat = Self.solid(color)

        let shaftLen = length * 0.66
        let shaft = ModelEntity(
            mesh: .generateBox(width: length * 0.06, height: length * 0.03, depth: shaftLen),
            materials: [mat])
        shaft.position = [0, 0, shaftLen / 2]
        root.addChild(shaft)

        let head = ModelEntity(
            mesh: .generateCone(height: length * 0.34, radius: length * 0.11),
            materials: [mat])
        // Cone points +Y by default; rotate +90° about X to point +Z.
        head.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        head.position = [0, 0, shaftLen + length * 0.17]
        root.addChild(head)
        return root
    }

    /// Yaw (about +Y) that turns local +Z into the downhill fall-line dir.
    static func orientation(forFallLine v: SIMD2<Float>) -> simd_quatf {
        guard v.x != 0 || v.y != 0 else { return simd_quatf(angle: 0, axis: [0, 1, 0]) }
        let angle = atan2(v.x, v.y)   // +Z (0,1) → (sin, cos)
        return simd_quatf(angle: angle, axis: [0, 1, 0])
    }

    private static func solid(_ color: SimpleMaterial.Color) -> SimpleMaterial {
        SimpleMaterial(color: color, roughness: 0.5, isMetallic: false)
    }
}
