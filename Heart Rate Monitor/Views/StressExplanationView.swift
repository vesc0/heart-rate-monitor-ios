import SwiftUI

extension StressBand {
    var color: Color {
        switch self {
        case .low: .green
        case .moderate: .orange
        case .high: .red
        }
    }
}

struct StressExplanationView: View {
    let estimate: StressEstimate
    let explanation: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(estimate.contributorSummary)

            if let explanation {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Apple Intelligence explanation", systemImage: "apple.intelligence")
                        .font(.footnote.weight(.semibold))
                    Text(explanation)
                }
            }

            if !estimate.topContributions.isEmpty {
                Divider()

                Text("SHAP contributions")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)

                Text("The model’s baseline was \(estimate.baseline, format: .percent.precision(.fractionLength(1))). These are the largest shifts, in percentage points.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                ForEach(estimate.topContributions) { item in
                    let points = item.percentagePoints
                    let direction = points > 0 ? "raised" : "lowered"
                    let magnitude = abs(points).formatted(.number.precision(.fractionLength(1)))
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.metric.displayName)
                        Spacer(minLength: 8)
                        Text("\(points > 0 ? "+" : "−")\(magnitude) pp")
                            .monospacedDigit()
                            .foregroundStyle(points > 0 ? Color.orange : Color.teal)
                    }
                    .font(.subheadline)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(item.metric.displayName) \(direction) the estimate by \(magnitude) percentage points")
                }
            }

            Text("This wellness estimate comes from a camera reading of your pulse.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
