import Foundation

struct UsagePace: Equatable {
    /// Used quota minus elapsed time, expressed in percentage points.
    let percentagePoints: Double

    var isDeficit: Bool { percentagePoints > 0 }

    var summary: String {
        let magnitude = abs(percentagePoints)
        let rounded = (magnitude * 10).rounded() / 10
        let value = rounded == 0 && magnitude > 0
            ? "<0.1"
            : String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), rounded)
                .replacingOccurrences(of: ".0", with: "")
        return isDeficit
            ? L10n.t("\(value)% deficit")
            : L10n.t("\(value)% reserved")
    }
}

/// The colour band for the notch's split pace glow. A positive delta means
/// quota is being spent faster than time is passing; a negative one means it
/// is being held in reserve.
enum UsagePaceBand: Equatable {
    case deeplyAhead
    case slightlyAhead
    case slightlyBehind
    case deeplyBehind

    static func band(for pace: UsagePace) -> UsagePaceBand {
        let delta = pace.percentagePoints
        if delta > 15 { return .deeplyAhead }
        if delta > 0 { return .slightlyAhead }
        if delta >= -15 { return .slightlyBehind }
        return .deeplyBehind
    }
}

struct UsagePaceIndicator: Equatable {
    let pace: UsagePace

    var band: UsagePaceBand { UsagePaceBand.band(for: pace) }
}

/// Pace indicators for every provider cell with a timed reading for a window.
struct UsagePaceIndicators: Equatable {
    let fiveHourBySnapshotID: [String: UsagePaceIndicator]
    let weeklyBySnapshotID: [String: UsagePaceIndicator]
    let primaryRingBySnapshotID: [String: UsagePaceIndicator]
    let weeklyRingBySnapshotID: [String: UsagePaceIndicator]

    static func make(from snapshots: [ProviderSnapshot], now: Date) -> UsagePaceIndicators {
        UsagePaceIndicators(
            fiveHourBySnapshotID: indicators(in: snapshots, now: now) { $0.fiveHourWindow },
            weeklyBySnapshotID: indicators(in: snapshots, now: now) { $0.weeklyLimitWindow },
            primaryRingBySnapshotID: indicators(in: snapshots, now: now) { $0.headline },
            weeklyRingBySnapshotID: indicators(in: snapshots, now: now) { $0.weeklyWindow }
        )
    }

    private static func indicators(
        in snapshots: [ProviderSnapshot],
        now: Date,
        window: (ProviderSnapshot) -> LimitWindow?
    ) -> [String: UsagePaceIndicator] {
        var result: [String: UsagePaceIndicator] = [:]
        for snapshot in snapshots {
            guard snapshot.kind == .usage,
                  let pace = window(snapshot)?.usagePace(now: now) else { continue }
            result[snapshot.id] = UsagePaceIndicator(pace: pace)
        }
        return result
    }
}

extension LimitWindow {
    func usagePace(now: Date) -> UsagePace? {
        guard let usedFraction, usedFraction.isFinite, usedFraction >= 0,
              let duration, duration.isFinite, duration > 0,
              let resetsAt else { return nil }
        let remainingTime = resetsAt.timeIntervalSince(now)
        guard remainingTime.isFinite, remainingTime > 0 else { return nil }
        // Provider and device clocks can put a fresh reset just beyond one full cycle.
        let remainingFraction = min(remainingTime / duration, 1)
        let elapsedFraction = 1 - remainingFraction
        // Once the allowance is exhausted there is no negative quota to account for.
        let spentFraction = min(usedFraction, 1)
        return UsagePace(
            percentagePoints: (spentFraction - elapsedFraction) * 100
        )
    }
}
