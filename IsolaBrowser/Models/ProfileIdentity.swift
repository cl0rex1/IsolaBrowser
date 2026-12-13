import Foundation
import SwiftUI

/// Ephemeral visual identity assigned to each tab's isolated WebKit profile.
/// Exists strictly in RAM to help the user visually distinguish separate containers.
struct ProfileIdentity: Equatable, Identifiable {
    let id: UUID
    let shortCode: String
    let colorIndex: Int
    let createdAt: Date

    private static let palette: [Color] = [
        Color(red: 0.35, green: 0.78, blue: 0.98), // Cyan
        Color(red: 0.68, green: 0.52, blue: 0.98), // Violet
        Color(red: 0.32, green: 0.85, blue: 0.62), // Mint
        Color(red: 0.98, green: 0.62, blue: 0.34), // Amber
        Color(red: 0.96, green: 0.42, blue: 0.64), // Rose
        Color(red: 0.45, green: 0.66, blue: 1.00), // Cobalt
        Color(red: 0.85, green: 0.78, blue: 0.32), // Gold
        Color(red: 0.36, green: 0.84, blue: 0.80)  // Teal
    ]

    init(colorSeed: Int? = nil) {
        let uuid = UUID()
        self.id = uuid
        let hex = uuid.uuidString.replacingOccurrences(of: "-", with: "")
        self.shortCode = "#" + String(hex.prefix(4)).uppercased()
        self.colorIndex = abs(colorSeed ?? Int.random(in: 0..<Self.palette.count)) % Self.palette.count
        self.createdAt = Date()
    }

    var accentColor: Color {
        Self.palette[colorIndex]
    }
}
