import SwiftUI

enum Health: Int, Comparable {
    case unknown = 0, good = 1, caution = 2, bad = 3

    static func < (a: Health, b: Health) -> Bool { a.rawValue < b.rawValue }

    var label: String {
        switch self {
        case .good: return "Gut"
        case .caution: return "Vorsicht"
        case .bad: return "Schlecht"
        case .unknown: return "Unbekannt"
        }
    }

    var color: Color {
        switch self {
        case .good: return Color(red: 0.18, green: 0.70, blue: 0.35)
        case .caution: return Color(red: 0.90, green: 0.66, blue: 0.09)
        case .bad: return Color(red: 0.85, green: 0.23, blue: 0.23)
        case .unknown: return Color.gray
        }
    }

    var symbol: String {
        switch self {
        case .good: return "internaldrive"
        case .caution: return "exclamationmark.triangle"
        case .bad: return "xmark.octagon"
        case .unknown: return "questionmark.circle"
        }
    }
}

struct SmartAttribute: Identifiable {
    let id: String          // Anzeige-ID (hex)
    let name: String
    let current: Int?
    let worst: Int?
    let threshold: Int?
    let raw: String
    var rawValue: Int? = nil
    let status: Health
}

struct InfoRow: Identifiable {
    var id: String { key }
    let key: String
    let value: String
}

struct Drive: Identifiable {
    let id: String              // diskN
    var model: String
    var serial: String
    var firmware: String
    var capacityBytes: Int64
    var connection: String      // intern / USB / Thunderbolt …
    var protocolName: String    // NVMe / ATA / …
    var isSolidState: Bool
    var health: Health
    var lifePercent: Int?
    var temperature: Int?
    var powerOnHours: Int?
    var powerCycles: Int?
    var readTB: Double?
    var writtenTB: Double?
    var extraRows: [InfoRow]
    var transferMode: String? = nil
    var standard: String? = nil
    var features: String? = nil
    var attributes: [SmartAttribute]
    var smartAvailable: Bool
    var message: String?

    var capacityText: String {
        ByteCountFormatter.string(fromByteCount: capacityBytes, countStyle: .decimal)
    }

    /// Ab welcher Temperatur die Anzeige gelb bzw. rot wird.
    var tempLimits: (warn: Int, hot: Int) {
        if protocolName == "NVMe" { return (60, 70) }
        return isSolidState ? (55, 65) : (50, 55)
    }

    var tempColor: Color {
        guard let t = temperature else { return .gray }
        if t >= tempLimits.hot { return Health.bad.color }
        if t >= tempLimits.warn { return Health.caution.color }
        return Color(red: 0.24, green: 0.52, blue: 0.88)
    }
}
