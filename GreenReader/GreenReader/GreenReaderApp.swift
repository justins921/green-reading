//
//  GreenReaderApp.swift
//  GreenReader
//
//  visionOS practice tool: render any Westhaven green at true scale on the
//  floor (or on a tabletop) and read the break.
//

import SwiftUI
import RealityKit

@main
struct GreenReaderApp: App {
    @State private var appModel = AppModel()
    @State private var immersionStyle: ImmersionStyle = .mixed

    init() {
        // Register custom components once at launch.
        GreenSurfaceTag.registerComponent()
    }

    var body: some SwiftUI.Scene {
        WindowGroup {
            LauncherView()
                .environment(appModel)
        }
        .windowStyle(.plain)
        .defaultSize(width: 460, height: 680)

        ImmersiveSpace(id: AppModel.immersiveSpaceID) {
            ImmersiveView()
                .environment(appModel)
        }
        .immersionStyle(selection: $immersionStyle, in: .mixed)
    }
}
