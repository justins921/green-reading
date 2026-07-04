//
//  ReadoutView.swift
//  GreenReader
//
//  The floating panel anchored above the ball. Shows the numbers this whole
//  app exists for: slope % (the AimPoint input), fall-line direction,
//  ball→pin distance, and elevation change.
//

import SwiftUI

struct ReadoutView: View {
    let read: PuttRead?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let read {
                HStack(spacing: 8) {
                    Circle()
                        .fill(SlopeColor.color(for: read.slopePercent))
                        .frame(width: 16, height: 16)
                        .overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1))
                    Text(String(format: "%.1f%% slope", read.slopePercent))
                        .font(.title3.weight(.semibold))
                }

                Label(compass(read.fallLineLocal), systemImage: "arrow.down.forward")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Divider().opacity(0.4)

                if let dist = read.distanceFeet {
                    row("Distance", String(format: "%.1f ft", dist))
                }
                if let dz = read.elevationInches {
                    let updown = dz >= 0 ? "uphill" : "downhill"
                    row("Elevation", String(format: "%+.1f in (%@)", dz, updown))
                }
                if read.distanceFeet == nil {
                    Text("Tap to drop a ball for distance & elevation")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            } else {
                Text("Tap the green: 1st = pin, 2nd = ball")
                    .font(.subheadline)
            }
        }
        .padding(14)
        .frame(width: 260, alignment: .leading)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit().fontWeight(.medium)
        }
        .font(.subheadline)
    }

    /// Rough compass label for the downhill direction in green-local XZ.
    /// +Z is the "bottom/near" edge of the source map, +X is to the right.
    private func compass(_ v: SIMD2<Float>) -> String {
        guard v.x != 0 || v.y != 0 else { return "Flat" }
        let angle = atan2(v.x, v.y) * 180 / .pi   // 0 = +Z
        let dirs = ["Near", "Near-right", "Right", "Far-right",
                    "Far", "Far-left", "Left", "Near-left"]
        let idx = Int(((angle + 360).truncatingRemainder(dividingBy: 360)) / 45 + 0.5) % 8
        return "Downhill: \(dirs[idx])"
    }
}
