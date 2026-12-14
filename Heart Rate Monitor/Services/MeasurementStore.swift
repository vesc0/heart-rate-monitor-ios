import Foundation

struct MeasurementStore {
    private static let legacyLogKey = "HeartRateLog"
    private let defaults: UserDefaults
    private let directory: URL

    init(
        directory: URL = URL.applicationSupportDirectory.appending(path: "Measurements", directoryHint: .isDirectory),
        defaults: UserDefaults = .standard
    ) {
        self.directory = directory
        self.defaults = defaults
    }

    private var file: URL { directory.appending(path: "history.json", directoryHint: .notDirectory) }

    func load() throws -> [HeartRateEntry] {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            guard let cached = defaults.data(forKey: Self.legacyLogKey) else {
                clearLegacyCache()
                return []
            }
            let entries = try JSONDecoder().decode([HeartRateEntry].self, from: cached)
            try save(entries)
            clearLegacyCache()
            return entries
        }

        let entries = try JSONDecoder().decode([HeartRateEntry].self, from: data)
        clearLegacyCache()
        return entries
    }

    func save(_ entries: [HeartRateEntry]) throws {
        let data = try JSONEncoder().encode(entries)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var directory = directory
        var settings = URLResourceValues()
        settings.isExcludedFromBackup = true
        try directory.setResourceValues(settings)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func clearLegacyCache() {
        defaults.removeObject(forKey: Self.legacyLogKey)
        defaults.removeObject(forKey: "HeartRateLog.pendingCreates")
        defaults.removeObject(forKey: "HeartRateLog.pendingDeletes")
    }
}
