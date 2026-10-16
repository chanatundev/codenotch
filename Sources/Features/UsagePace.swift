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
    /// Share of the window's cycle elapsed, from 0 at reset to just under 1 —
    /// where the fill *should* be. Nil when the window never says when it
    /// rolls, so there is no cycle to be through.
    func elapsedFraction(now: Date) -> Double? {
        guard let duration, duration.isFinite, duration > 0,
              let resetsAt else { return nil }
        let remainingTime = resetsAt.timeIntervalSince(now)
        guard remainingTime.isFinite, remainingTime > 0 else { return nil }
        // Provider and device clocks can put a fresh reset just beyond one full cycle.
        return 1 - min(remainingTime / duration, 1)
    }

    /// Where the card's pace tick sits on the window's bar, 0...1 from the
    /// leading edge: the elapsed share when the bar reads used, mirrored to
    /// the expected-remaining share when it reads remaining. Nil exactly when
    /// there is no cycle to mark.
    func paceMarkerFraction(now: Date, showingRemaining: Bool) -> Double? {
        guard let elapsed = elapsedFraction(now: now) else { return nil }
        return min(max(Percent.metered(elapsed, showingRemaining: showingRemaining), 0), 1)
    }

    func usagePace(now: Date) -> UsagePace? {
        guard let usedFraction, usedFraction.isFinite, usedFraction >= 0,
              let elapsedFraction = elapsedFraction(now: now) else { return nil }
        // Once the allowance is exhausted there is no negative quota to account for.
        let spentFraction = min(usedFraction, 1)
        return UsagePace(
            percentagePoints: (spentFraction - elapsedFraction) * 100
        )
    }
}

/// Where a window ends up if it keeps being used at the rate it has been so far.
struct UsageProjection {
    /// The share of the limit used by the reset, at the current rate. Above 1
    /// when the limit runs out first.
    let fractionAtReset: Double
    /// When the limit runs out at the current rate, if that is before the reset.
    let limitReachedAt: Date?

    var runsOut: Bool { limitReachedAt != nil }
}

extension LimitWindow {
    /// Straight-line: what has been used, over the share of the window gone.
    ///
    /// Nil for the first fifteenth of a window — two days of a month. A rate
    /// taken from a few hours is a rate taken from one busy morning, and a
    /// warning colour that flickers on with the first request of the month and
    /// off again by lunchtime trains people to ignore it.
    func usageProjection(now: Date) -> UsageProjection? {
        guard let usedFraction, usedFraction.isFinite, usedFraction >= 0,
              // Spent already: nothing left to forecast.
              usedFraction < 1,
              let duration, duration.isFinite, duration > 0,
              let resetsAt else { return nil }
        let remainingTime = resetsAt.timeIntervalSince(now)
        guard remainingTime.isFinite, remainingTime > 0 else { return nil }
        let elapsed = duration - min(remainingTime, duration)
        guard elapsed >= duration / 15 else { return nil }

        let ratePerSecond = usedFraction / elapsed
        let atReset = usedFraction + ratePerSecond * remainingTime
        let reachedAt = atReset > 1
            ? now.addingTimeInterval((1 - usedFraction) / ratePerSecond)
            : nil
        return UsageProjection(fractionAtReset: atReset, limitReachedAt: reachedAt)
    }
}
