import Foundation

struct UsagePace: Equatable {
    /// Used quota minus elapsed time, expressed in percentage points of total quota.
    ///
    /// Positive is a deficit (burning too fast, runs out early); negative is
    /// held in reserve. `burnPoints` flips the sign, so the reserve that is
    /// about to expire unused reads positive for the burn-deficit sort.
    let percentagePoints: Double

    /// Relative pace delta: ((Actual - Expected) / Expected) * 100%.
    ///
    /// Positive is ahead of pace (burning faster than expected rate);
    /// negative is behind pace (burning slower than expected rate).
    let relativePercentage: Double

    init(percentagePoints: Double, relativePercentage: Double? = nil) {
        self.percentagePoints = percentagePoints
        self.relativePercentage = relativePercentage ?? percentagePoints
    }

    var isDeficit: Bool { percentagePoints > 0 }

    /// The waste risk, in points: remaining quota minus remaining time.
    /// Positive is urgent (much left, little time), negative means ahead
    /// of burn (in deficit). Nil pace has no burn figure.
    var burnPoints: Double { -percentagePoints }

    var isBurnUrgent: Bool { burnPoints > 0 }

    enum Evaluation: Equatable {
        case onPace
        case ahead(points: Double)
        case behind(points: Double)

        var isAhead: Bool {
            if case .ahead = self { return true }
            return false
        }

        var isBehind: Bool {
            if case .behind = self { return true }
            return false
        }

        var isOnPace: Bool { self == .onPace }
    }

    /// Evaluates the relative pace against the cycle.
    ///
    /// If the delta is small enough (magnitude < 0.1, or rounded to zero tenths),
    /// it is `.onPace`. Otherwise positive relativePercentage is `.ahead` (burning
    /// faster than expected rate) and negative is `.behind` (burning slower).
    func evaluate(threshold: Double = 0.1) -> Evaluation {
        let magnitude = abs(relativePercentage)
        let rounded = (magnitude * 10).rounded() / 10
        if rounded == 0 || magnitude < threshold {
            return .onPace
        }
        return relativePercentage > 0
            ? .ahead(points: relativePercentage)
            : .behind(points: -relativePercentage)
    }

    var formattedPoints: String {
        formattedValue(abs(percentagePoints))
    }

    var formattedRelative: String {
        formattedValue(abs(relativePercentage))
    }

    var formattedMagnitude: String {
        formattedRelative
    }

    private func formattedValue(_ magnitude: Double) -> String {
        let rounded = (magnitude * 10).rounded() / 10
        return rounded == 0 && magnitude > 0
            ? "<0.1"
            : String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), rounded)
                .replacingOccurrences(of: ".0", with: "")
    }

    var summary: String {
        summary(behindAhead: false)
    }

    func summary(behindAhead: Bool) -> String {
        if behindAhead {
            switch evaluate() {
            case .onPace:
                return L10n.t("On pace")
            case .ahead:
                return L10n.t("\(formattedRelative)% ahead of pace")
            case .behind:
                return L10n.t("\(formattedRelative)% behind pace")
            }
        } else {
            return isDeficit
                ? L10n.t("\(formattedPoints)% deficit")
                : L10n.t("\(formattedPoints)% reserved")
        }
    }
}

typealias PaceEvaluation = UsagePace.Evaluation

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
        let points = (spentFraction - elapsedFraction) * 100

        let relative: Double
        if elapsedFraction > 0 {
            relative = ((spentFraction - elapsedFraction) / elapsedFraction) * 100
        } else {
            relative = spentFraction > 0 ? 100 : 0
        }

        return UsagePace(
            percentagePoints: points,
            relativePercentage: relative
        )
    }

    /// The burn deficit for this window, in points: remaining quota minus
    /// remaining time. Positive means quota will expire unused unless burn
    /// accelerates (the 70%-left-with-23h-left case). Nil exactly when
    /// there is no cycle to measure against — the same windows pace skips.
    func burnDeficitPoints(now: Date) -> Double? {
        usagePace(now: now).map(\.burnPoints)
    }
}

extension ProviderSnapshot {
    /// The most urgent burn deficit across every timed window, in points.
    ///
    /// The max, not the headline: a weekly allowance expiring in 23h is
    /// urgent even where the 5-hour session beside it is comfortable, and
    /// sorting by the headline alone would bury it. Nil when no window
    /// carries a clock — nothing timed, nothing to burn down.
    func maxBurnDeficit(now: Date) -> Double? {
        windows.compactMap { $0.burnDeficitPoints(now: now) }.max()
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
