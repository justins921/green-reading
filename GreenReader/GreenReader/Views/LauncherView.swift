//
//  LauncherView.swift
//  GreenReader
//
//  The control window: pick a hole, open/close the immersive space, switch
//  scale, drive the exaggeration slider, and flip the overlay toggles. All of
//  these update the live scene without leaving the space.
//

import SwiftUI

struct LauncherView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace

    var body: some View {
        @Bindable var model = appModel

        NavigationStack {
            Form {
                spaceSection            // Show / Hide green — kept at the top
                holeSection(model: $model)
                displaySection(model: $model)
                overlaySection(model: $model)
                legendSection
            }
            .navigationTitle("Green Reader")
        }
        .onChange(of: appModel.scaleMode) { _, newMode in
            appModel.verticalExaggeration = newMode.defaultExaggeration
            appModel.persist()
        }
        .onChange(of: appModel.selectedHole) {
            appModel.resetPlacements()   // a new green invalidates ball/pin
            appModel.persist()
        }
        .onChange(of: appModel.verticalExaggeration) { appModel.persist() }
        .onChange(of: appModel.showFallLineGrid) { appModel.persist() }
        .onChange(of: appModel.showContours) { appModel.persist() }
        .onChange(of: appModel.useFloorAnchor) { appModel.persist() }
        .onChange(of: appModel.surfaceStyle) { appModel.persist() }
    }

    // MARK: - Hole picker

    private func holeSection(model: Bindable<AppModel>) -> some View {
        Section("Hole") {
            Picker("Westhaven hole", selection: model.selectedHole) {
                ForEach(HoleCatalog.holeNumbers, id: \.self) { n in
                    Text("Hole \(n)").tag(n)
                }
            }
            .pickerStyle(.menu)

            let s = HoleCatalog.shared.summary(for: appModel.selectedHole)
            LabeledContent("Size") {
                Text(String(format: "%.0f × %.0f yd", s.widthYards, s.depthYards))
            }
            LabeledContent("Relief") {
                Text(String(format: "%.0f in", s.reliefInches))
            }
            if s.synthetic {
                Label("Sample surface — bundle westhaven-hole-\(s.hole).json",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    // MARK: - Display

    private func displaySection(model: Bindable<AppModel>) -> some View {
        Section("Display") {
            Picker("Scale", selection: model.scaleMode) {
                ForEach(ScaleMode.allCases) { m in Text(m.title).tag(m) }
            }
            .pickerStyle(.segmented)

            Picker("Surface", selection: model.surfaceStyle) {
                ForEach(SurfaceStyle.allCases) { s in Text(s.title).tag(s) }
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading) {
                HStack {
                    Text("Vertical exaggeration")
                    Spacer()
                    Text(String(format: "%.1f×", appModel.verticalExaggeration))
                        .monospacedDigit().foregroundStyle(.secondary)
                }
                Slider(value: model.verticalExaggeration,
                       in: ScaleMode.exaggerationRange,
                       step: 0.1)
            }

            Toggle("Anchor to floor (off = fixed anchor for Simulator)",
                   isOn: model.useFloorAnchor)
        }
    }

    // MARK: - Overlays

    private func overlaySection(model: Bindable<AppModel>) -> some View {
        Section("Overlays") {
            Toggle("Fall-line arrows (whole green)", isOn: model.showFallLineGrid)
            Toggle("Contour lines (every inch)", isOn: model.showContours)
            Button(role: .destructive) {
                appModel.resetPlacements()
            } label: {
                Label("Reset ball & pin", systemImage: "arrow.counterclockwise")
            }
        }
    }

    // MARK: - Legend

    private var legendSection: some View {
        Section("Slope legend") {
            ForEach(SlopeColor.bands.indices, id: \.self) { i in
                let band = SlopeColor.bands[i]
                HStack {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color(.sRGB,
                                    red: Double(band.rgb.0) / 255,
                                    green: Double(band.rgb.1) / 255,
                                    blue: Double(band.rgb.2) / 255))
                        .frame(width: 26, height: 16)
                    Text(band.label)
                    Spacer()
                }
                .font(.caption)
            }
        }
    }

    // MARK: - Open / close space

    private var spaceSection: some View {
        Section {
            switch appModel.immersiveState {
            case .closed:
                Button {
                    Task {
                        appModel.immersiveState = .opening
                        switch await openImmersiveSpace(id: AppModel.immersiveSpaceID) {
                        case .opened: break
                        default: appModel.immersiveState = .closed
                        }
                    }
                } label: {
                    Label("Show green", systemImage: "figure.golf")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            case .opening:
                ProgressView().frame(maxWidth: .infinity)
            case .open:
                Button(role: .destructive) {
                    Task {
                        await dismissImmersiveSpace()
                        appModel.immersiveState = .closed
                    }
                } label: {
                    Label("Hide green", systemImage: "xmark.circle")
                        .frame(maxWidth: .infinity)
                }
            }

            if appModel.immersiveState == .open {
                Text("Walk the green. Tap it: 1st tap = pin, 2nd = ball, more = move ball. Long-press to reset.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
