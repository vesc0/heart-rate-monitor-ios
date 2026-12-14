import Foundation

enum StressAnalysisError: LocalizedError {
    case insufficientBeats
    case invalidMeasurement
    case modelUnavailable

    var errorDescription: String? {
        switch self {
        case .insufficientBeats:
            "Too few clear beats for a stress estimate. Keep your fingertip still and try again."
        case .invalidMeasurement:
            "This measurement could not be analyzed. Try another session."
        case .modelUnavailable:
            "The on-device stress model could not be loaded."
        }
    }
}

actor StressPredictor {
    static let shared = StressPredictor()
    private var forest: StressForest?

    func analyze(rrMilliseconds: [Double]) throws -> StressEstimate {
        try Task.checkCancellation()
        guard let measurement = HRVFeatures.compute(rrMilliseconds: rrMilliseconds) else {
            throw StressAnalysisError.insufficientBeats
        }

        let model = try forest ?? StressForest.bundled()
        forest = model
        return try model.estimate(features: measurement.values)
    }
}

struct StressForest: Decodable {
    private struct Tree: Decodable {
        let features: [Int]
        let leftChildren: [Int]
        let rightChildren: [Int]
        let thresholds: [Double]
        let probabilities: [Double]
        let covers: [Double]

        func isValid(metricCount: Int) -> Bool {
            let count = features.count
            guard count > 0,
                  [leftChildren.count, rightChildren.count, thresholds.count,
                   probabilities.count, covers.count].allSatisfy({ $0 == count }) else { return false }

            return features.indices.allSatisfy { node in
                guard covers[node].isFinite, covers[node] > 0,
                      (0...1).contains(probabilities[node]) else { return false }
                if features[node] == -2 { return leftChildren[node] == -1 && rightChildren[node] == -1 }
                return (0..<metricCount).contains(features[node])
                    && thresholds[node].isFinite
                    && leftChildren[node] != rightChildren[node]
                    && ((node + 1)..<count).contains(leftChildren[node])
                    && ((node + 1)..<count).contains(rightChildren[node])
            }
        }

        func hotChild(at node: Int, for input: [Double]) -> Int {
            input[features[node]] <= thresholds[node] ? leftChildren[node] : rightChildren[node]
        }

        func probability(for input: [Double]) -> Double {
            var node = 0
            while features[node] >= 0 {
                node = hotChild(at: node, for: input)
            }
            return probabilities[node]
        }
    }

    private let version: Int
    private let metrics: [HRVMetric]
    private let means: [Double]
    private let scales: [Double]
    private let integrationPoints: [Double]
    private let integrationWeights: [Double]
    private let trees: [Tree]

    static func bundled(in bundle: Bundle = .main) throws -> StressForest {
        guard let url = bundle.url(forResource: "StressForest", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let forest = try? PropertyListDecoder().decode(Self.self, from: data),
              forest.isValid else {
            throw StressAnalysisError.modelUnavailable
        }
        return forest
    }

    private var isValid: Bool {
        version == 1
            && metrics.count == HRVMetric.allCases.count && Set(metrics) == Set(HRVMetric.allCases)
            && means.count == metrics.count && means.allSatisfy(\.isFinite)
            && scales.count == metrics.count && scales.allSatisfy { $0.isFinite && $0 > 0 }
            && !integrationPoints.isEmpty && integrationPoints.count == integrationWeights.count
            && integrationPoints.allSatisfy { (0...1).contains($0) }
            && integrationWeights.allSatisfy { $0.isFinite && $0 > 0 }
            && !trees.isEmpty && trees.allSatisfy { $0.isValid(metricCount: metrics.count) }
    }

    func estimate(features: [HRVMetric: Double]) throws -> StressEstimate {
        let input = try metrics.enumerated().map { index, metric in
            guard let value = features[metric] else { throw StressAnalysisError.invalidMeasurement }
            // scikit-learn applies the scaler in float64, then traverses trees with float32 inputs.
            let scaled = Float((value - means[index]) / scales[index])
            guard scaled.isFinite else { throw StressAnalysisError.invalidMeasurement }
            return Double(scaled)
        }

        var probability = 0.0
        var baseline = 0.0
        var shap = PathShap(
            featureCount: metrics.count,
            points: integrationPoints,
            weights: integrationWeights
        )
        for tree in trees {
            try Task.checkCancellation()
            probability += tree.probability(for: input)
            baseline += tree.probabilities[0]
            shap.visit(tree, node: 0, input: input)
        }

        let count = Double(trees.count)
        let contributions = zip(metrics, shap.values).map { metric, value in
            StressContribution(metric: metric, impact: value / count)
        }
        .sorted { abs($0.impact) > abs($1.impact) }

        return StressEstimate(probability: probability / count, baseline: baseline / count, contributions: contributions)
    }

    // Exact path-dependent TreeSHAP. For a leaf, each unique split feature has
    // two factors: its product of training cover fractions when unknown, and
    // whether the measurement follows every split on that feature when known.
    // The Shapley weight is the integral over t in [0, 1] of the product of
    // all other features' interpolated factors. The exported Gauss-Legendre
    // rule integrates this polynomial exactly, up to floating-point rounding.
    private struct PathShap {
        private struct Split {
            let feature: Int
            var unknown: Double
            var known: Double
        }

        private let points: [Double]
        private let weights: [Double]
        private var path: [Split] = []
        private var prefix: [Double]
        private var factors: [Double]
        private(set) var values: [Double]

        init(featureCount: Int, points: [Double], weights: [Double]) {
            self.points = points
            self.weights = weights
            prefix = Array(repeating: 1, count: featureCount + 1)
            factors = Array(repeating: 0, count: featureCount)
            values = Array(repeating: 0, count: featureCount)
            path.reserveCapacity(featureCount)
        }

        mutating func visit(_ tree: Tree, node: Int, input: [Double]) {
            let feature = tree.features[node]
            guard feature >= 0 else {
                addLeaf(probability: tree.probabilities[node])
                return
            }

            let existing = path.firstIndex { $0.feature == feature }
            let index = existing ?? path.count
            let original = existing.map { path[$0] } ?? Split(feature: feature, unknown: 1, known: 1)
            if existing == nil { path.append(original) }

            let hot = tree.hotChild(at: node, for: input)
            for child in [tree.leftChildren[node], tree.rightChildren[node]] {
                path[index].unknown = original.unknown * tree.covers[child] / tree.covers[node]
                path[index].known = child == hot ? original.known : 0
                visit(tree, node: child, input: input)
            }

            if existing == nil {
                path.removeLast()
            } else {
                path[index] = original
            }
        }

        private mutating func addLeaf(probability: Double) {
            guard probability != 0 else { return }
            for (point, weight) in zip(points, weights) {
                for i in path.indices {
                    let split = path[i]
                    factors[i] = (1 - point) * split.unknown + point * split.known
                    prefix[i + 1] = prefix[i] * factors[i]
                }
                // Prefix and suffix products omit the current feature without dividing by its factor.
                var suffix = probability * weight
                for i in path.indices.reversed() {
                    let split = path[i]
                    values[split.feature] += (split.known - split.unknown) * prefix[i] * suffix
                    suffix *= factors[i]
                }
            }
        }
    }
}
