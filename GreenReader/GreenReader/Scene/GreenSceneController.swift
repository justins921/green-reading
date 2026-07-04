//
//  GreenSceneController.swift
//  GreenReader
//
//  Owns the RealityKit scene graph for the immersive space and keeps it in
//  sync with `AppModel`. One instance lives for the lifetime of the space, so
//  switching holes / scales / toggles never restarts anything.
//
//  Transform strategy:
//   * The green model carries all display transform:
//       scale    = [s, s·exagg, s]   (exaggeration is Y-only, applied here —
//                                      never baked into the mesh)
//       position = [0, heightAboveFloor, 0]
//   * Ball / pin / arrows are children of the green model so they follow it,
//     but each counter-scales by [1/s, 1/(s·exagg), 1/s] to stay natural size.
//     Their local Y positions add a small offset divided by the Y scale so the
//     world-space gap to the surface is constant regardless of exaggeration.
//

import RealityKit
import SwiftUI
import simd

@MainActor
final class GreenSceneController {

    private weak var appModel: AppModel?

    private var rootAnchor: AnchorEntity?   // single anchor, added to the scene once
    private var greenModel: ModelEntity?
    private var modelCache: [Int: ModelEntity] = [:]

    // Persistent markers, re-parented onto the active green.
    private let ballEntity = Markers.makeBall()
    private let pinEntity = Markers.makePin()
    private let ballArrow = Markers.makeArrow(length: 0.16,
                                              color: .init(white: 0.05, alpha: 1))
    private let gridRoot = Entity()
    private var gridArrows: [(entity: ModelEntity, x: Int, y: Int)] = []

    private var readoutEntity: Entity?

    // Change tracking
    private var currentHole: Int?
    private var lastScale: Float = .nan
    private var lastExagg: Float = .nan
    private var lastFloorAnchor: Bool?
    private var lastGridHole: Int?
    private var lastContours: Bool?
    private var lastStyle: SurfaceStyle?
    private var lastTextureHole: Int?

    private var s: Float = 1        // current uniform scale
    private var exagg: Float = 1    // current vertical exaggeration

    // MARK: - Setup

    func makeRoot(appModel: AppModel, readout: Entity?) -> Entity {
        self.appModel = appModel
        self.readoutEntity = readout
        let anchor = AnchorEntity(world: .zero)
        rootAnchor = anchor
        setAnchoring(floor: appModel.useFloorAnchor)
        lastFloorAnchor = appModel.useFloorAnchor
        readout?.components.set(BillboardComponent())
        sync(appModel: appModel)
        return anchor
    }

    /// Re-target the same anchor entity — no re-parenting, so the anchoring
    /// system keeps tracking it and the green stays put.
    private func setAnchoring(floor: Bool) {
        guard let anchor = rootAnchor else { return }
        if floor {
            anchor.anchoring = AnchoringComponent(.plane(.horizontal,
                                                         classification: .floor,
                                                         minimumBounds: [0.5, 0.5]))
        } else {
            // Simulator-friendly fixed anchor a couple meters ahead.
            var t = matrix_identity_float4x4
            t.columns.3 = [0, 0, -2.2, 1]
            anchor.anchoring = AnchoringComponent(.world(transform: t))
        }
    }

    // MARK: - Per-update sync

    func sync(appModel: AppModel) {
        guard rootAnchor != nil else { return }

        if lastFloorAnchor != appModel.useFloorAnchor {
            setAnchoring(floor: appModel.useFloorAnchor)
            lastFloorAnchor = appModel.useFloorAnchor
        }

        installGreen(for: appModel.selectedHole)
        applyTransforms(appModel: appModel)
        applyTexture(appModel: appModel)
        applyMarkers(appModel: appModel)
        applyGrid(appModel: appModel)
    }

    private func installGreen(for hole: Int) {
        guard currentHole != hole, let anchor = rootAnchor else { return }

        greenModel?.removeFromParent()
        let model: ModelEntity
        if let cached = modelCache[hole] {
            model = cached
        } else {
            let g = HoleCatalog.shared.green(for: hole)
            model = GreenBuilder.makeModel(from: g)
            modelCache[hole] = model
            attachCollision(to: model, from: g)   // async; taps land once ready
        }
        anchor.addChild(model)
        greenModel = model

        // Placement state is cleared by the launcher when the hole changes
        // (an action context, never during this update). Here we only detach
        // the marker entities; they re-attach when the user taps the new green.
        model.addChild(gridRoot)
        ballEntity.removeFromParent()
        pinEntity.removeFromParent()
        ballArrow.removeFromParent()
        currentHole = hole
        lastGridHole = nil // grid must rebuild for the new surface
    }

    /// Generate the static-mesh collider off the main actor, then attach it.
    /// Runs on the MainActor (inherited by `Task`), so the entity mutation is
    /// safe; taps become active a moment after the green first appears.
    private func attachCollision(to model: ModelEntity, from g: GreenData) {
        Task { [weak model] in
            guard let model,
                  let shape = try? await GreenBuilder.staticMeshShape(from: g) else { return }
            model.components.set(CollisionComponent(shapes: [shape]))
        }
    }

    private func applyTransforms(appModel: AppModel) {
        guard let model = greenModel else { return }
        s = appModel.scaleMode.uniformScale
        exagg = appModel.verticalExaggeration
        model.transform.scale = [s, s * exagg, s]
        model.position = [0, appModel.scaleMode.heightAboveFloor, 0]

        if lastScale != s || lastExagg != exagg {
            updateCounterScales()
            lastScale = s; lastExagg = exagg
        }
    }

    private func applyTexture(appModel: AppModel) {
        guard let model = greenModel else { return }
        // Rebuild the material only when style / contours / hole changed.
        guard lastContours != appModel.showContours
                || lastStyle != appModel.surfaceStyle
                || lastTextureHole != appModel.selectedHole else { return }
        let g = HoleCatalog.shared.green(for: appModel.selectedHole)
        model.model?.materials = [GreenBuilder.material(for: g,
                                                        style: appModel.surfaceStyle,
                                                        contours: appModel.showContours)]
        lastContours = appModel.showContours
        lastStyle = appModel.surfaceStyle
        lastTextureHole = appModel.selectedHole
    }

    // MARK: - Counter scaling

    private var counterScale: SIMD3<Float> { [1 / s, 1 / (s * exagg), 1 / s] }
    /// Local Y offset that lands `meters` above the surface in world space.
    private func yOffset(_ meters: Float) -> Float { meters / (s * exagg) }

    private func updateCounterScales() {
        let cs = counterScale
        ballEntity.scale = cs
        pinEntity.scale = cs
        ballArrow.scale = cs
        for a in gridArrows { a.entity.scale = cs }
        // Re-seat Y offsets that depend on the Y scale.
        if let (x, y) = appModel?.ballGrid { positionBall(x: x, y: y) }
        if let (x, y) = appModel?.pinGrid { positionPin(x: x, y: y) }
        reseatGridArrows()
    }

    // MARK: - Markers & placement

    /// Called by the view on a spatial tap; `world` is a scene-space point.
    func handleWorldTap(_ world: SIMD3<Float>) {
        guard let appModel, let model = greenModel else { return }
        let local = model.convert(position: world, from: nil)
        let g = HoleCatalog.shared.green(for: appModel.selectedHole)
        let raw = g.gridCoord(fromLocal: local)
        guard let cell = g.nearestMasked(to: raw.x, raw.y) else { return }

        if appModel.pinGrid == nil {
            appModel.pinGrid = cell
        } else if appModel.ballGrid == nil {
            appModel.ballGrid = cell
        } else {
            appModel.ballGrid = cell    // subsequent taps move the ball
        }
        applyMarkers(appModel: appModel)
    }

    func reset() {
        appModel?.resetPlacements()
        ballEntity.removeFromParent()
        pinEntity.removeFromParent()
        ballArrow.removeFromParent()
        readoutEntity?.removeFromParent()
    }

    private func applyMarkers(appModel: AppModel) {
        guard let model = greenModel else { return }

        if let (x, y) = appModel.pinGrid {
            if pinEntity.parent == nil { model.addChild(pinEntity) }
            pinEntity.scale = counterScale
            positionPin(x: x, y: y)
        } else {
            pinEntity.removeFromParent()
        }

        if let (x, y) = appModel.ballGrid {
            if ballEntity.parent == nil { model.addChild(ballEntity) }
            if ballArrow.parent == nil { model.addChild(ballArrow) }
            ballEntity.scale = counterScale
            ballArrow.scale = counterScale
            positionBall(x: x, y: y)

            // Downhill arrow at the ball.
            let g = HoleCatalog.shared.green(for: appModel.selectedHole)
            ballArrow.orientation = Markers.orientation(forFallLine: g.fallLine(x, y))

            // Attach the readout above the ball.
            if let readout = readoutEntity {
                if readout.parent !== ballEntity { ballEntity.addChild(readout) }
                readout.position = [0, 0.22, 0]   // ball-local (already natural)
            }
        } else {
            ballEntity.removeFromParent()
            ballArrow.removeFromParent()
            readoutEntity?.removeFromParent()
        }

        recomputeRead(appModel: appModel)
    }

    private func positionBall(x: Int, y: Int) {
        guard let appModel else { return }
        let g = HoleCatalog.shared.green(for: appModel.selectedHole)
        var p = g.localPosition(x, y)
        p.y += yOffset(0.028)                 // rest on top of the surface
        ballEntity.position = p
        var ap = g.localPosition(x, y)
        ap.y += yOffset(0.006)                 // arrow just above the surface
        ballArrow.position = ap
    }

    private func positionPin(x: Int, y: Int) {
        guard let appModel else { return }
        let g = HoleCatalog.shared.green(for: appModel.selectedHole)
        pinEntity.position = g.localPosition(x, y)
    }

    private func recomputeRead(appModel: AppModel) {
        // Only ever assign when the value actually changes — this method runs
        // inside the RealityView update, so a redundant write would loop.
        guard let (bx, by) = appModel.ballGrid else {
            if appModel.read != nil { appModel.read = nil }
            return
        }
        let g = HoleCatalog.shared.green(for: appModel.selectedHole)

        var read = PuttRead(slopePercent: g.slopePercent(bx, by),
                            fallLineLocal: g.fallLine(bx, by),
                            distanceFeet: nil,
                            elevationInches: nil)

        if let (px, py) = appModel.pinGrid {
            let dxm = Float(bx - px) * g.cellSizeMeters
            let dzm = Float(by - py) * g.cellSizeMeters
            read.distanceFeet = sqrt(dxm * dxm + dzm * dzm) * 3.28084
            read.elevationInches = (g.elev(px, py) - g.elev(bx, by)) * 39.3701
        }
        if appModel.read != read { appModel.read = read }
    }

    // MARK: - Fall-line grid

    private func applyGrid(appModel: AppModel) {
        gridRoot.isEnabled = appModel.showFallLineGrid
        guard appModel.showFallLineGrid else { return }
        guard lastGridHole != appModel.selectedHole else {
            reseatGridArrows(); return
        }
        buildGrid(for: appModel.selectedHole)
        lastGridHole = appModel.selectedHole
    }

    private func buildGrid(for hole: Int) {
        for a in gridArrows { a.entity.removeFromParent() }
        gridArrows.removeAll()

        let g = HoleCatalog.shared.green(for: hole)
        // ~1.2 m spacing between arrows.
        let step = max(4, Int((1.2 / g.cellSizeMeters).rounded()))
        var y = step / 2
        while y < g.gridHeight {
            var x = step / 2
            while x < g.gridWidth {
                defer { x += step }
                guard g.inGreen(x, y) else { continue }
                let pct = g.slopePercent(x, y)
                guard pct >= 0.4 else { continue }
                let len = min(0.06 + pct * 0.02, 0.16)
                let arrow = Markers.makeArrow(length: len,
                                              color: .init(white: 0.12, alpha: 1))
                arrow.orientation = Markers.orientation(forFallLine: g.fallLine(x, y))
                gridRoot.addChild(arrow)
                gridArrows.append((arrow, x, y))
            }
            y += step
        }
        reseatGridArrows()
    }

    private func reseatGridArrows() {
        guard let appModel else { return }
        let g = HoleCatalog.shared.green(for: appModel.selectedHole)
        let cs = counterScale
        for a in gridArrows {
            a.entity.scale = cs
            var p = g.localPosition(a.x, a.y)
            p.y += yOffset(0.004)
            a.entity.position = p
        }
    }
}
