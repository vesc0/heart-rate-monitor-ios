import Foundation
import FoundationModels

enum AppleIntelligenceExplanation {
    @MainActor static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    @MainActor
    static func generate(for estimate: StressEstimate) async -> String? {
        let model = SystemLanguageModel.default
        let contributors = estimate.topContributions.prefix(3)
        guard model.isAvailable, !contributors.isEmpty else { return nil }

        let details = contributors.map { item in
            let metric = item.metric.definition
            let direction = item.impact > 0 ? "raised" : "lowered"
            return "\(metric.name) (\(metric.meaning)) \(direction) the model's estimate"
        }.joined(separator: "\n")

        let session = LanguageModelSession(model: model) {
            """
            Explain in plain English how the supplied heart rate measures affected a model estimate.
            Write one or two short sentences. Use only the supplied definitions and directions.
            Discuss effects on the estimate. Avoid claims about what caused the person's stress,
            any new scores, diagnoses, and advice. Write plain text without headings or lists.
            """
        }

        do {
            let response = try await session.respond(
                to: Prompt(details),
                options: GenerationOptions(temperature: 0.2, maximumResponseTokens: 120)
            )
            let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        } catch {
            return nil
        }
    }
}
