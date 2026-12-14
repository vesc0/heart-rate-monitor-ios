import Foundation

// A 60-second window, long enough for the frequency-domain HRV features the
// stress model expects.
final class StressViewModel: PPGMeasurementViewModel {
    @Published private(set) var stressResult: StressEstimate?
    @Published private(set) var explanation: String?
    @Published private(set) var isPredicting = false
    @Published private(set) var isWritingExplanation = false

    private var analysisTask: Task<Void, Never>?

    init() { super.init(measureDuration: 60) }

    deinit { analysisTask?.cancel() }

    override func reset() {
        analysisTask?.cancel()
        analysisTask = nil
        super.reset()
        stressResult = nil
        explanation = nil
        isPredicting = false
        isWritingExplanation = false
    }

    func dismissResult() {
        reset()
        phase = .idle
    }

    override func measurementDidFinish() {
        let rr = intervals.map { $0 * 1000 }
        isPredicting = true
        analysisTask = Task { @MainActor [weak self] in
            let estimate: StressEstimate
            do {
                estimate = try await StressPredictor.shared.analyze(rrMilliseconds: rr)
            } catch {
                guard !Task.isCancelled else { return }
                self?.errorMessage = error.localizedDescription
                self?.isPredicting = false
                return
            }

            guard !Task.isCancelled else { return }
            self?.stressResult = estimate
            self?.isPredicting = false

            guard AppleIntelligenceExplanation.isAvailable, !estimate.topContributions.isEmpty else { return }
            self?.isWritingExplanation = true
            let explanation = await AppleIntelligenceExplanation.generate(for: estimate)
            guard !Task.isCancelled else { return }
            self?.explanation = explanation
            self?.isWritingExplanation = false
        }
    }
}
