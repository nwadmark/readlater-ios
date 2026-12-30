import SwiftUI
#if os(iOS)
import Foundation
#endif

enum Stage: String, Codable, CaseIterable {
    case saved = "SAVED", reading = "IN_PROGRESS", finished = "FINISHED"

    var label: String {
        switch self {
        case .saved: return "To Read"
        case .reading: return "In Progress"
        case .finished: return "Finished"
        }
    }

    var tint: Color {
        switch self {
        case .saved: return azure
        case .reading: return Color(red: 0.82, green: 0.45, blue: 0.10)
        case .finished: return Color(red: 0.07, green: 0.54, blue: 0.40)
        }
    }
}

struct Article: Identifiable, Codable, Equatable {
    var id: String
    var url: String
    var title: String?
    var status: Stage = .saved
    var synopsis: String?
    var createdAt: Double = 0
    var host: String {
        #if os(iOS)
        let value = URL(string: url)?.host ?? url
        #else
        let value = url.split(separator: "/").dropFirst().first.map(String.init) ?? url
        #endif
        return value.hasPrefix("www.") ? String(value.dropFirst(4)) : value
    }
    var name: String { title ?? host }
    func matches(_ query: String) -> Bool {
        query.isEmpty || name.lowercased().contains(query.lowercased()) ||
            url.lowercased().contains(query.lowercased())
    }
}

struct Shelf: Codable {
    var items: [Article] = []
    var pins: [String] = []
    var grid = false
    #if os(iOS)
    var queue: [Change] = []
    #endif

    mutating func pin(_ id: String) {
        if pins.contains(id) { pins.removeAll { $0 == id } }
        else { pins.insert(id, at: 0) }
    }
    func filtered(_ query: String, _ filter: Int) -> [Article] {
        let matches = items.filter { item in
            item.matches(query) && (filter == 0 || (filter == 4 ? pins.contains(item.id) :
                item.status == Stage.allCases[filter - 1]))
        }
        return matches.filter { pins.contains($0.id) } + matches.filter { !pins.contains($0.id) }
    }
}

let azure = Color(red: 0.12, green: 0.34, blue: 0.86)
