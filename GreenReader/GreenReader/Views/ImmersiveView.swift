//
//  ImmersiveView.swift
//  GreenReader
//
//  The mixed-immersion space: a RealityView driven by the scene controller,
//  plus spatial-tap (place) and long-press (reset) gestures on the green.
//

import SwiftUI
import RealityKit

struct ImmersiveView: View {
    @Environment(AppModel.self) private var appModel
    @State private var controller = GreenSceneController()

    var body: some View {
        RealityView { content, attachments in
            let readout = attachments.entity(for: "readout")
            let root = controller.makeRoot(appModel: appModel, readout: readout)
            content.add(root)
        } update: { _, _ in
            controller.sync(appModel: appModel)
        } attachments: {
            Attachment(id: "readout") {
                ReadoutView(read: appModel.read)
            }
        }
        .gesture(
            SpatialTapGesture()
                .targetedToEntity(where: .has(GreenSurfaceTag.self))
                .onEnded { value in
                    let world = value.convert(value.location3D, from: .local, to: .scene)
                    controller.handleWorldTap(world)
                }
        )
        .gesture(
            LongPressGesture(minimumDuration: 0.6)
                .targetedToEntity(where: .has(GreenSurfaceTag.self))
                .onEnded { _ in controller.reset() }
        )
        .onAppear { appModel.immersiveState = .open }
        .onDisappear { appModel.immersiveState = .closed }
    }
}
