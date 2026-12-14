import XCTest
@testable import Heart_Rate_Monitor

final class StressForestTests: XCTestCase {
    private struct ReferenceCase: Decodable {
        let features: [String: Double]
        let probability: Double
        let baseline: Double
        let contributions: [String: Double]
    }

    func testBundledForestMatchesPythonPredictionAndTreeShap() throws {
        let forest = try StressForest.bundled()
        let url = try XCTUnwrap(Bundle(for: Self.self).url(
            forResource: "StressReferenceCases", withExtension: "json"
        ))
        let cases = try JSONDecoder().decode([ReferenceCase].self, from: Data(contentsOf: url))

        for (index, reference) in cases.enumerated() {
            let features = try Dictionary(uniqueKeysWithValues: reference.features.map { name, value in
                (try XCTUnwrap(HRVMetric(rawValue: name)), value)
            })
            let estimate = try forest.estimate(features: features)
            XCTAssertEqual(estimate.probability, reference.probability, accuracy: 1e-12, "Case \(index)")
            XCTAssertEqual(estimate.baseline, reference.baseline, accuracy: 1e-12, "Case \(index)")
            XCTAssertEqual(estimate.contributions.count, reference.contributions.count)

            for item in estimate.contributions {
                let name = item.metric.rawValue
                let expected = try XCTUnwrap(reference.contributions[name])
                XCTAssertEqual(item.impact, expected, accuracy: 1e-12, "Case \(index), \(name)")
            }

            let totalImpact = estimate.contributions.reduce(0) { $0 + $1.impact }
            XCTAssertEqual(estimate.baseline + totalImpact, estimate.probability, accuracy: 1e-12)
            XCTAssertLessThanOrEqual(estimate.topContributions.count, 6)
        }
    }

    func testModelRejectsIncompleteFeatures() throws {
        let forest = try StressForest.bundled()
        XCTAssertThrowsError(try forest.estimate(features: [.meanHR: 80])) { error in
            XCTAssertEqual(error as? StressAnalysisError, .invalidMeasurement)
        }
    }
}
