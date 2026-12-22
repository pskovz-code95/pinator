import Foundation

struct CacheFile: Codable {
    var quotes: [Quote]
    var assignments: [DayAssignment]
}

enum QuoteCache {
    static func load() -> CacheFile? {
        guard let url = try? fileURL("cache.json"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(CacheFile.self, from: data)
    }

    static func save(_ cache: CacheFile) {
        guard let url = try? fileURL("cache.json"),
              let data = try? JSONEncoder().encode(cache) else {
            return
        }
        try? data.write(to: url, options: .atomic)
    }

    static func loadFavorites() -> [Quote] {
        guard let url = try? fileURL("favorites.json"),
              let data = try? Data(contentsOf: url),
              let quotes = try? JSONDecoder().decode([Quote].self, from: data) else {
            return []
        }
        return quotes
    }

    static func saveFavorites(_ quotes: [Quote]) {
        guard let url = try? fileURL("favorites.json"),
              let data = try? JSONEncoder().encode(quotes) else {
            return
        }
        try? data.write(to: url, options: .atomic)
    }

    static func loadSupport() -> SupportInfo? {
        guard let url = try? fileURL("support.json"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(SupportInfo.self, from: data)
    }

    static func saveSupport(_ info: SupportInfo) {
        guard let url = try? fileURL("support.json"),
              let data = try? JSONEncoder().encode(info) else {
            return
        }
        try? data.write(to: url, options: .atomic)
    }

    static func loadSchedule() -> DeviceSchedule? {
        guard let url = try? fileURL("device_schedule.json"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(DeviceSchedule.self, from: data)
    }

    static func saveSchedule(_ schedule: DeviceSchedule) {
        guard let url = try? fileURL("device_schedule.json"),
              let data = try? JSONEncoder().encode(schedule) else {
            return
        }
        try? data.write(to: url, options: .atomic)
    }

    private static func fileURL(_ name: String) throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = base.appendingPathComponent("Pinator", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(name)
    }
}
