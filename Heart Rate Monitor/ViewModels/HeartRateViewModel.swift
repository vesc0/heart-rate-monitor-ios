import Foundation
import SwiftUI

class HeartRateViewModel: ObservableObject {
    // Phase / UI
    @Published var phase: SessionPhase = .idle
    @Published var currentBPM: Int? = nil
    @Published var heartScale: CGFloat = 1.0
    @Published var secondsLeft: Int = 0
    @Published private(set) var log: [HeartRateEntry] = []
    @Published var historyError: String?
    @Published var canShowBPM: Bool = false
    @Published private(set) var isAppleHealthSyncEnabled: Bool

    // Taps & computation
    private var tapTimes: [Date] = []
    // Exposed read-only flag for the View
    var hasTapped: Bool {
        !tapTimes.isEmpty
    }
    
    private var validIntervals: [TimeInterval] = []
    private let smoothingWindow = 5

    // Durations
    private let measureDuration: TimeInterval = 12
    private let previewDuration: TimeInterval = 10
    private let minValidInterval: TimeInterval = 0.27
    private let maxValidInterval: TimeInterval = 1.50
    private let bpmRevealAfter: TimeInterval = 4.0

    // Timers
    private var phaseTimer: Timer?
    private var countdownTimer: Timer?
    private var autoBeatTimer: Timer?
    private var bpmRevealTimer: Timer?

    private let beatHaptic = UIImpactFeedbackGenerator(style: .medium)

    private let historyStore = MeasurementStore()
    private var hasLoadedHistory = false
    private let healthSyncEnabledKey = "AppleHealthSyncEnabled"
    private let healthKit = HealthKitService.shared

    init() {
        isAppleHealthSyncEnabled = UserDefaults.standard.bool(forKey: healthSyncEnabledKey)
        _ = loadHistoryIfNeeded()
    }

    // MARK: - Session
    func startSession() {
        invalidateAllTimers()
        resetInMemoryOnly()
        phase = .measuring
        beatHaptic.prepare()
        // Timer starts on first tap
    }

    func recordTap() {
        guard phase == .measuring else { return }
        let now = Date()
        
        // If this is the first tap in measuring, start the 12s measurement countdown
        if phase == .measuring && tapTimes.isEmpty {
            startPhase(duration: measureDuration)
            scheduleBPMReveal(after: bpmRevealAfter)
        }
        
        tapTimes.append(now)

        // Compute interval if not first tap
        if let last = tapTimes.dropLast().last {
            let interval = now.timeIntervalSince(last)
            guard interval >= minValidInterval, interval <= maxValidInterval else { return }

            validIntervals.append(interval)
            updateLiveBPM()

            // Pulse heart on user tap only
            pulseHeart()
        }
    }

    private func finishMeasuring() {
        // Manual mode: end immediately at 12s
        updateLiveBPM()
        endSession()
    }

    private func endSession() {
        let finalBPM = computeAverageBPM(from: validIntervals)
        currentBPM = finalBPM

        phase = .finished
        invalidateAllTimers()
    }

    func startNewSession() {
        invalidateAllTimers()
        resetInMemoryOnly()
        phase = .idle
    }
    
    func stopSession() {
        invalidateAllTimers()
        resetInMemoryOnly()
        phase = .idle
    }

    // MARK: - Phase timers
    private func startPhase(duration: TimeInterval) {
        secondsLeft = Int(duration)
        countdownTimer?.invalidate()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            guard let self = self else { return }
            self.secondsLeft -= 1
            if self.secondsLeft <= 0 { t.invalidate() }
        }

        phaseTimer?.invalidate()
        phaseTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            if self.phase == .measuring {
                self.finishMeasuring()
            }
        }
    }
    
    private func scheduleBPMReveal(after delay: TimeInterval) {
        canShowBPM = false
        bpmRevealTimer?.invalidate()
        bpmRevealTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.canShowBPM = true
        }
    }

    // MARK: - Heart beat (manual: only on tap)
    private func startAutoBeat() {
        // Not used in manual mode anymore
        autoBeatTimer?.invalidate()
    }

    private func pulseHeart() {
        beatHaptic.impactOccurred()
        beatHaptic.prepare()
        withAnimation(.easeInOut(duration: 0.12)) {
            self.heartScale = 1.2
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            withAnimation(.easeInOut(duration: 0.12)) {
                self.heartScale = 1.0
            }
        }
    }

    // MARK: - BPM math
    private func updateLiveBPM() {
        let bpm = computeAverageBPM(from: Array(validIntervals.suffix(smoothingWindow)))
        currentBPM = bpm
        // No autoBeat in manual
    }

    private func computeAverageBPM(from intervals: [TimeInterval]) -> Int? {
        guard !intervals.isEmpty else { return nil }
        let avg = intervals.reduce(0, +) / Double(intervals.count)
        guard avg > 0 else { return nil }
        return Int(60.0 / avg)
    }

    // MARK: - Helpers
    private func resetInMemoryOnly() {
        currentBPM = nil
        heartScale = 1.0
        secondsLeft = 0
        tapTimes.removeAll()
        validIntervals.removeAll()
        canShowBPM = false
    }

    private func invalidateAllTimers() {
        phaseTimer?.invalidate(); phaseTimer = nil
        countdownTimer?.invalidate(); countdownTimer = nil
        autoBeatTimer?.invalidate(); autoBeatTimer = nil
        bpmRevealTimer?.invalidate(); bpmRevealTimer = nil
    }

    // MARK: - Persistence

    func addEntry(_ entry: HeartRateEntry) -> Bool {
        guard loadHistoryIfNeeded(), persist([entry] + log) else { return false }
        if isAppleHealthSyncEnabled {
            Task {
                _ = await healthKit.saveHeartRate(bpm: entry.bpm, at: entry.date, id: entry.id)
            }
        }
        return true
    }

    func setAppleHealthSyncEnabled(_ enabled: Bool) {
        isAppleHealthSyncEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: healthSyncEnabledKey)
    }

    struct AppleHealthExportResult {
        let exportedCount: Int
        let failedCount: Int
        let totalCount: Int
    }

    func exportHistoryToAppleHealth() async -> AppleHealthExportResult {
        let snapshot = log
        guard !snapshot.isEmpty else {
            return AppleHealthExportResult(exportedCount: 0, failedCount: 0, totalCount: 0)
        }

        let authorized = await healthKit.ensureWriteAuthorization()
        guard authorized else {
            return AppleHealthExportResult(exportedCount: 0, failedCount: snapshot.count, totalCount: snapshot.count)
        }

        var exported = 0
        var failed = 0
        for entry in snapshot {
            let ok = await healthKit.saveHeartRate(bpm: entry.bpm, at: entry.date, id: entry.id)
            if ok { exported += 1 } else { failed += 1 }
        }

        return AppleHealthExportResult(exportedCount: exported, failedCount: failed, totalCount: snapshot.count)
    }

    func deleteEntries(ids: Set<UUID>) {
        guard loadHistoryIfNeeded() else { return }
        _ = persist(log.filter { !ids.contains($0.id) })
    }

    #if DEBUG
    func seedDemoEntries(_ entries: [HeartRateEntry]) {
        guard loadHistoryIfNeeded(), log.isEmpty else { return }
        _ = persist(entries)
    }
    #endif

    @discardableResult
    func loadHistoryIfNeeded() -> Bool {
        guard !hasLoadedHistory else { return true }
        do {
            log = try historyStore.load()
            hasLoadedHistory = true
            return true
        } catch {
            historyError = "Your saved measurements could not be opened. Try again when your device is unlocked."
            return false
        }
    }

    private func persist(_ entries: [HeartRateEntry]) -> Bool {
        do {
            try historyStore.save(entries)
            log = entries
            return true
        } catch {
            historyError = "The change could not be saved on this device. Please try again."
            return false
        }
    }
}
