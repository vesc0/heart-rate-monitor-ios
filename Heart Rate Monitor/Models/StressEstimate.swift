import Foundation

struct HRVMeasurement {
    let sdnn: Double
    let medianRR: Double
    let cvRR: Double
    let rmssd: Double
    let pnn50: Double
    let pnn20: Double
    let meanHR: Double
    let stdHR: Double
    let minHR: Double
    let maxHR: Double
    let hrRange: Double
    let lfPower: Double
    let hfPower: Double
    let lfHfRatio: Double
    let totalPower: Double
    let lfNorm: Double
    let sd1: Double
    let sd2: Double
    let sdRatio: Double

    var values: [HRVMetric: Double] {
        Dictionary(uniqueKeysWithValues: HRVMetric.allCases.map { ($0, self[keyPath: $0.definition.value]) })
    }
}

enum HRVMetric: String, CaseIterable, Codable, Sendable {
    case sdnn, rmssd, pnn50, pnn20, sd1, sd2
    case medianRR = "median_rr"
    case cvRR = "cv_rr"
    case meanHR = "mean_hr"
    case stdHR = "std_hr"
    case minHR = "min_hr"
    case maxHR = "max_hr"
    case hrRange = "hr_range"
    case lfPower = "lf_power"
    case hfPower = "hf_power"
    case lfHfRatio = "lf_hf_ratio"
    case totalPower = "total_power"
    case lfNorm = "lf_norm"
    case sdRatio = "sd_ratio"

    var definition: (value: KeyPath<HRVMeasurement, Double>, name: String, meaning: String) {
        switch self {
        case .sdnn: (\.sdnn, "SDNN", "overall variation in time between beats")
        case .medianRR: (\.medianRR, "Median beat interval", "typical time between beats")
        case .cvRR: (\.cvRR, "Relative beat interval variability", "variation in beat timing relative to the average interval")
        case .rmssd: (\.rmssd, "RMSSD", "short-term variation between consecutive beat intervals")
        case .pnn50: (\.pnn50, "pNN50", "share of consecutive beat intervals that differ by more than 50 milliseconds")
        case .pnn20: (\.pnn20, "pNN20", "share of consecutive beat intervals that differ by more than 20 milliseconds")
        case .meanHR: (\.meanHR, "Average heart rate", "average beats per minute")
        case .stdHR: (\.stdHR, "Heart rate variation", "how much the heart rate varied")
        case .minHR: (\.minHR, "Minimum heart rate", "slowest heart rate in the recording")
        case .maxHR: (\.maxHR, "Maximum heart rate", "fastest heart rate in the recording")
        case .hrRange: (\.hrRange, "Heart rate range", "difference between the fastest and slowest heart rates")
        case .lfPower: (\.lfPower, "LF power", "strength of slower rhythms in beat timing")
        case .hfPower: (\.hfPower, "HF power", "strength of faster rhythms in beat timing")
        case .lfHfRatio: (\.lfHfRatio, "LF/HF ratio", "relative strength of slower and faster rhythms in beat timing")
        case .totalPower: (\.totalPower, "Total spectral power", "combined strength of rhythms in beat timing across both measured bands")
        case .lfNorm: (\.lfNorm, "Normalized LF power", "share of measured rhythm strength in the lower frequency band")
        case .sd1: (\.sd1, "Poincaré SD1", "short-term spread of consecutive beat intervals")
        case .sd2: (\.sd2, "Poincaré SD2", "broader spread of beat intervals")
        case .sdRatio: (\.sdRatio, "SD2/SD1 ratio", "broader interval spread relative to short-term spread")
        }
    }

    var displayName: String { definition.name }
}

struct StressContribution: Identifiable, Codable, Equatable, Sendable {
    let metric: HRVMetric
    let impact: Double

    var id: HRVMetric { metric }
    var percentagePoints: Double { 100 * impact }
}

enum StressBand: String {
    case low = "Low"
    case moderate = "Moderate"
    case high = "High"

    init(percentage: Double) {
        if percentage >= 70 {
            self = .high
        } else if percentage >= 40 {
            self = .moderate
        } else {
            self = .low
        }
    }
}

struct StressEstimate: Codable, Equatable, Sendable {
    let probability: Double
    let baseline: Double
    let contributions: [StressContribution]

    var percentage: Double { (probability * 1000).rounded(.toNearestOrEven) / 10 }
    var score: Int { Int(percentage.rounded()) }
    var band: StressBand { StressBand(percentage: percentage) }

    var topContributions: [StressContribution] {
        Array(contributions.filter { abs($0.percentagePoints) >= 0.05 }.prefix(6))
    }

    var contributorSummary: String {
        let names = topContributions.prefix(3).map { $0.metric.displayName }
        guard !names.isEmpty else { return "The measured features had little effect on this estimate." }
        return "The strongest influences on this estimate came from \(names.formatted(.list(type: .and)))."
    }
}
