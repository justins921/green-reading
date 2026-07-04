//
//  AppModel.swift
//  GreenReader
//
//  Shared, observable app state: which hole, which scale, exaggeration,
//  toggles, immersive-space status, and the live putt read. Settings persist
//  through UserDefaults (see `persist()`), called from the launcher's
//  `.onChange` hooks — no `didSet` on tracked properties, which keeps this
//  clean under the @Observable macro.
//

import SwiftUI
import simd

enum ScaleMode: String, CaseIterable, Identifiable {
    case oneToOne
    case tabletop

    var id: String { rawValue }
    var title: String { self == .oneToOne ? "1:1 (Floor)" : "Tabletop" }

    /// Uniform world scale applied to the green model.
    var uniformScale: Float { self == .oneToOne ? 1.0 : 0.04 }
    /// Height of the green's base above the anchored floor.
    var heightAboveFloor: Float { self == .oneToOne ? 0.0 : 0.9 }
    /// Default vertical exaggeration when entering this mode.
    var defaultExaggeration: Float { self == .oneToOne ? 1.0 : 2.5 }

    static let exaggerationRange: ClosedRange<Float> = 1.0...4.0
}

enum SurfaceStyle: String, CaseIterable, Identifiable {
    case slope
    case grass

    var id: String { rawValue }
    var title: String { self == .slope ? "Slope heatmap" : "Realistic grass" }
}

/// A single computed putt read for the readout panel.
struct PuttRead: Equatable {
    var slopePercent: Float
    var fallLineLocal: SIMD2<Float>   // downhill unit dir in green-local XZ
    var distanceFeet: Float?          // nil until a pin is placed
    var elevationInches: Float?       // ball→pin, + = uphill putt
}

@Observable
final class AppModel {
    static let immersiveSpaceID = "GreenSpace"

    enum ImmersiveState { case closed, opening, open }
    var immersiveState: ImmersiveState = .closed

    // Selections & display
    var selectedHole: Int
    var scaleMode: ScaleMode
    var verticalExaggeration: Float
    var showFallLineGrid: Bool
    var showContours: Bool
    var useFloorAnchor: Bool
    var surfaceStyle: SurfaceStyle

    // Placement (grid coords on the current green)
    var pinGrid: (x: Int, y: Int)?
    var ballGrid: (x: Int, y: Int)?

    // Live read shown in the readout attachment
    var read: PuttRead?

    init() {
        selectedHole = Defaults.selectedHole
        let mode = ScaleMode(rawValue: Defaults.scaleMode) ?? .oneToOne
        scaleMode = mode
        verticalExaggeration = Defaults.exaggeration ?? mode.defaultExaggeration
        showFallLineGrid = Defaults.fallLineGrid
        showContours = Defaults.contours
        useFloorAnchor = Defaults.floorAnchor
        surfaceStyle = SurfaceStyle(rawValue: Defaults.surfaceStyle) ?? .slope
    }

    func resetPlacements() {
        pinGrid = nil
        ballGrid = nil
        read = nil
    }

    /// Persist all user-facing settings. Called from the launcher on change.
    func persist() {
        Defaults.selectedHole = selectedHole
        Defaults.scaleMode = scaleMode.rawValue
        Defaults.exaggeration = verticalExaggeration
        Defaults.fallLineGrid = showFallLineGrid
        Defaults.contours = showContours
        Defaults.floorAnchor = useFloorAnchor
        Defaults.surfaceStyle = surfaceStyle.rawValue
    }
}

// MARK: - Persistence

private enum Defaults {
    private static let d = UserDefaults.standard

    static var selectedHole: Int {
        get { d.object(forKey: "selectedHole") as? Int ?? 7 }
        set { d.set(newValue, forKey: "selectedHole") }
    }
    static var scaleMode: String {
        get { d.string(forKey: "scaleMode") ?? ScaleMode.oneToOne.rawValue }
        set { d.set(newValue, forKey: "scaleMode") }
    }
    static var exaggeration: Float? {
        get { d.object(forKey: "exaggeration") as? Float }
        set { d.set(newValue, forKey: "exaggeration") }
    }
    static var fallLineGrid: Bool {
        get { d.bool(forKey: "fallLineGrid") }
        set { d.set(newValue, forKey: "fallLineGrid") }
    }
    static var contours: Bool {
        get { d.bool(forKey: "contours") }
        set { d.set(newValue, forKey: "contours") }
    }
    static var floorAnchor: Bool {
        get { d.object(forKey: "floorAnchor") as? Bool ?? true }
        set { d.set(newValue, forKey: "floorAnchor") }
    }
    static var surfaceStyle: String {
        get { d.string(forKey: "surfaceStyle") ?? SurfaceStyle.slope.rawValue }
        set { d.set(newValue, forKey: "surfaceStyle") }
    }
}
