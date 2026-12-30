import Foundation

struct Reading: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var value: String
    var unit: String = ""
    var category: String
    var source: String
    var date: Date? = nil
    var number: Double? = nil
    var sensitive: Bool = false
    var detail: String = ""
    var display: String { unit.isEmpty ? value : "\(value) \(unit)" }
    var masked: String { sensitive ? "••••••••" : display }
}

struct ImportedFile: Identifiable {
    let id = UUID()
    let name: String
    let readings: [Reading]
    let note: String
}

struct Report: Codable {
    let generated: Date
    let readings: [Reading]
}

extension Reading {
    static func live(_ name: String, _ value: String, _ category: String, source: String, unit: String = "", number: Double? = nil) -> Reading {
        Reading(name: name, value: value, unit: unit, category: category, source: source, date: Date(), number: number)
    }
}
