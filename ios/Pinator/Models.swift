import Foundation

struct Quote: Codable, Identifiable, Equatable, Hashable {
    var id: Int
    var text: String
    var author: String?
}

struct DayAssignment: Codable, Identifiable, Equatable {
    var date: String
    var quote: Quote

    var id: String { date }
}

struct SyncPayload: Codable, Equatable {
    var date: String
    var quotes: [Quote]
    var assignments: [DayAssignment]
}
