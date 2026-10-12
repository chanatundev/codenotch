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
    let snapshotID: String
    let pace: UsagePace

    var band: UsagePaceBand { UsagePaceBand.band(for: pace) }
}

/// One indicator for each horizon, selected independently from the provider
/// cells that have a timed reading for that window.
struct UsagePaceIndicators: Equatable {
    let fiveHour: UsagePaceIndicator?
    let weekly: UsagePaceIndicator?

    static func make(from snapshots: [ProviderSnapshot], now: Date) -> UsagePaceIndicators {
        UsagePaceIndicators(
            fiveHour: mostOffPace(in: snapshots, now: now) { $0.fiveHourWindow },
            weekly: mostOffPace(in: snapshots, now: now) { $0.weeklyLimitWindow }
        )
    }

    private static func mostOffPace(
        in snapshots: [ProviderSnapshot],
        now: Date,
        window: (ProviderSnapshot) -> LimitWindow?
    ) -> UsagePaceIndicator? {
        snapshots.compactMap { snapshot -> UsagePaceIndicator? in
            guard snapshot.kind == .usage,
                  let pace = window(snapshot)?.usagePace(now: now) else { return nil }
            return UsagePaceIndicator(snapshotID: snapshot.id, pace: pace)
        }
        .max {
            abs($0.pace.percentagePoints) < abs($1.pace.percentagePoints)
        }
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
