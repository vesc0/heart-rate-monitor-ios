import XCTest
@testable import Heart_Rate_Monitor

final class MeasurementStoreTests: XCTestCase {
    func testMigratesCachedRecordsAndKeepsNewEstimatesAfterReload() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let directory = FileManager.default.temporaryDirectory.appending(path: name)
        defer { try? FileManager.default.removeItem(at: directory) }

        defaults.set(
            Data(#"[{"id":"4DA89431-5F90-4607-8321-E7D951D74977","bpm":72,"date":0,"stressLevel":35,"activityState":"resting","stressExplanation":"Saved earlier"}]"#.utf8),
            forKey: "HeartRateLog"
        )
        let store = MeasurementStore(directory: directory, defaults: defaults)
        let migrated = try store.load()
        XCTAssertEqual(migrated.first?.stressLevel, 35)
        XCTAssertEqual(migrated.first?.activityState, .resting)
        XCTAssertEqual(migrated.first?.stressExplanation, "Saved earlier")
        XCTAssertNil(migrated.first?.stressEstimate)
        XCTAssertNil(defaults.data(forKey: "HeartRateLog"))

        let estimate = StressEstimate(
            probability: 0.7, baseline: 0.5, contributions: [StressContribution(metric: .rmssd, impact: 0.2)]
        )
        let entry = HeartRateEntry(bpm: 80, date: Date(timeIntervalSince1970: 100), stressEstimate: estimate)
        let updated = [entry] + migrated
        try store.save(updated)
        XCTAssertEqual(try store.load(), updated)
        XCTAssertEqual(try store.load().first?.stressLevel, 70)

        try store.save([])
        XCTAssertTrue(try store.load().isEmpty)
    }
}
