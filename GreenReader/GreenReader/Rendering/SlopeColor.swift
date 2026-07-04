//
//  SlopeColor.swift
//  GreenReader
//
//  The GolfLogix slope-% legend. This is the single source of truth for the
//  color bands — the baked texture and any SwiftUI legend both read from here.
//

import SwiftUI

enum SlopeColor {

    /// (label, upperBound %, r, g, b). Bands are half-open [prev, upper).
    static let bands: [(label: String, upper: Float, rgb: (UInt8, UInt8, UInt8))] = [
        ("< 0.5%",   0.5, (255, 255, 255)),
        ("0.5–1.5%", 1.5, (140, 200, 220)),
        ("1.5–2.5%", 2.5, (76, 145, 65)),
        ("2.5–3.5%", 3.5, (240, 200, 70)),
        ("3.5–4.5%", 4.5, (230, 150, 70)),
        ("4.5–5.5%", 5.5, (215, 110, 60)),
        ("5.5–6.5%", 6.5, (200, 60, 50)),
        ("> 6.5%",   .greatestFiniteMagnitude, (150, 40, 35)),
    ]

    /// Byte RGB for a slope percentage. Matches the starter's `color(_:)`.
    static func rgb(for pct: Float) -> (UInt8, UInt8, UInt8) {
        for band in bands where pct < band.upper { return band.rgb }
        return bands[bands.count - 1].rgb
    }

    static func color(for pct: Float) -> Color {
        let (r, g, b) = rgb(for: pct)
        return Color(.sRGB,
                     red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
    }
}
