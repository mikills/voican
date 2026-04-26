import Foundation

struct ConfirmedSegmentSnapshot: Equatable, Sendable {
    let startTime: TimeInterval
    let endTime: TimeInterval
    let text: String

    init(startTime: TimeInterval, endTime: TimeInterval, text: String) {
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
    }
}

struct ConfirmedSegmentTracker: Equatable, Sendable {
    private var emittedCount: Int = 0

    mutating func observe(confirmedSegments: [ConfirmedSegmentSnapshot]) -> String? {
        guard confirmedSegments.count > emittedCount else {
            return nil
        }

        let hadPriorEmission = emittedCount > 0
        let newSlice = Array(confirmedSegments[emittedCount..<confirmedSegments.count])
        emittedCount = confirmedSegments.count

        let cleaned = newSlice
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !cleaned.isEmpty else {
            return nil
        }

        let joined = cleaned.joined(separator: " ")
        return hadPriorEmission ? " " + joined : joined
    }

    mutating func reset() {
        emittedCount = 0
    }
}
