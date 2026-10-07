import Foundation

/// Which screen edge the notch is welded to.
///
/// The edge decides two things that ripple through the whole surface: which way
/// the provider stack runs, and which way the tooltip leaves. A side edge keeps
/// the original vertical column. Top and bottom turn the stack on its side —
/// four cells stacked vertically make the notch 401pt long, and hanging that off
/// the menu bar would reach a quarter of the way down the screen.
enum NotchEdge: String, CaseIterable, Identifiable {
    case right
    case left
    case top
    case bottom

    var id: String { rawValue }

    /// True when the screen edge itself runs vertically.
    var isVertical: Bool { self == .right || self == .left }

    /// True when provider cells run down the screen. Top uses a vertical
    /// column that grows inward from the top edge, like the side layouts.
    var stackIsVertical: Bool { isVertical || self == .top }

    /// Where the tooltip extends from the notch. Top opens to the right of its
    /// vertical column, matching the side layouts.
    enum TooltipDirection: Equatable {
        case leading    // card to the left of the notch
        case trailing   // card to the right of it
        case up         // card above it
        case down       // card below it
    }

    var tooltipDirection: TooltipDirection {
        switch self {
        case .right:  return .leading
        case .left:   return .trailing
        case .top:    return .trailing
        case .bottom: return .up
        }
    }

    /// A unit vector pointing at the bezel, in panel coordinates (y grows down,
    /// as it does in a flipped `NSHostingView` and in SwiftUI). This is the way
    /// the contents slide as the notch folds away into the edge.
    var outward: CGPoint {
        switch self {
        case .right:  return CGPoint(x: 1, y: 0)
        case .left:   return CGPoint(x: -1, y: 0)
        case .top:    return CGPoint(x: 0, y: -1)
        case .bottom: return CGPoint(x: 0, y: 1)
        }
    }

    /// A unit vector along the provider stack. Side and bottom stacks follow
    /// their screen edge; Top runs inward from the top edge.
    var alongDirection: CGPoint {
        stackIsVertical ? CGPoint(x: 0, y: 1) : CGPoint(x: 1, y: 0)
    }

    var title: String {
        switch self {
        case .right:  return L10n.t("Right")
        case .left:   return L10n.t("Left")
        case .top:    return L10n.t("Top")
        case .bottom: return L10n.t("Bottom")
        }
    }

    var explanation: String {
        switch self {
        case .right:
            return L10n.t("Attached to the right-hand screen edge. Option-drag to move up or down.")
        case .left:
            return L10n.t("Attached to the left-hand screen edge. Option-drag to move up or down.")
        case .top:
            return L10n.t("A vertical provider stack attached to the top edge, with the bar growing downward and widening to fit each reading.")
        case .bottom:
            return L10n.t("Attached to the bottom screen edge. Option-drag to move left or right.")
        }
    }
}
