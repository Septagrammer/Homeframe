import Foundation

/// Central adaptive presentation policy for the shared SwiftUI target.
///
/// The dashboard, room headers, sheets, and setup flow all derive
/// compact/regular behaviour from this one deterministic policy instead of
/// scattering width checks and magic numbers through views. All inputs are
/// plain values (container width plus an optional compact-size-class flag)
/// so the policy stays pure and directly unit-testable.
///
/// - Container width is the SwiftUI-provided viewport width (for example from
///   a `GeometryReader` or layout proposal), never `UIScreen.main.bounds`.
/// - `horizontalSizeClassIsCompact` mirrors
///   `horizontalSizeClass == .compact`. A compact size class always selects
///   compact layout; a regular size class still collapses to compact when the
///   actual container is narrow (for example a restored narrow Catalyst
///   window), which keeps cards and modals inside the visible viewport.
/// - Catalyst-only floating title/settings calibration stays behind a
///   compile-time platform check in views. This policy only exposes the
///   numeric nudges so tests can prove iPhone never uses the negative
///   Catalyst offsets.
enum AdaptivePresentation {
    // MARK: - Dashboard grid

    /// Existing device-card minimum from the Catalyst grid. A second column
    /// is admitted only when this width plus spacing still fits.
    static let cardMinimumWidth: Double = 290
    /// Existing device-card maximum from the Catalyst grid.
    static let cardMaximumWidth: Double = 420
    /// Spacing used between device cards.
    static let cardSpacing: Double = 16
    /// Compact cards deliberately trade horizontal detail for density. Two
    /// columns fit every supported iPhone portrait width without clipping.
    static let compactCardMinimumWidth: Double = 136
    static let compactCardSpacing: Double = 12
    /// Keeps a standard iPhone two-column card visibly landscape. Controls
    /// overlay a bounded content stack so they retain a 44 pt tap target
    /// without making the card taller.
    static let compactCardHeight: Double = 100
    /// Reserves enough horizontal space for the longest room-brightness value
    /// (`100%`). The value is also rendered as one fixed-size text run so the
    /// percent sign can never wrap below its number.
    static let roomBrightnessValueMinimumWidth: Double = 40
    /// Width below which layout is compact, regardless of size class.
    /// 600 matches the conventional compact/regular boundary and keeps all
    /// common iPhone portrait widths (320...430) compact.
    static let compactWidthThreshold: Double = 600

    /// Dense compact cards are an iOS presentation. Accessibility text sizes
    /// fall back to one full-width desktop-style card so labels and controls
    /// remain readable instead of being clipped into a fixed narrow column.
    static func usesCompactTwoColumnCards(
        isCatalyst: Bool,
        isAccessibilitySize: Bool
    ) -> Bool {
        !isCatalyst && !isAccessibilitySize
    }

    static func roomBrightnessValueText(_ brightness: Double) -> String {
        "\(Int(brightness.rounded()))%"
    }

    // MARK: - Margins

    /// Horizontal content margin on compact layouts (iPhone portrait).
    static let compactHorizontalMargin: Double = 16
    /// Horizontal content margin on regular layouts (iPad / Catalyst).
    static let regularHorizontalMargin: Double = 24

    // MARK: - Modal caps (regular widths)

    /// Existing fixed widths, preserved as maximum caps on regular layouts.
    static let deviceDetailsModalWidth: Double = 400
    static let settingsModalWidth: Double = 420
    static let sceneLibraryModalWidth: Double = 620
    static let setupWizardMaxWidth: Double = 680
    static let setupWizardMaxHeight: Double = 590

    // MARK: - Catalyst calibration (preserved)

    /// Calibrated offsets from `SettingsControlLayout` / `WindowTitleLayout`.
    static let catalystSettingsHorizontalNudge: Double = 2
    static let catalystSettingsVerticalNudge: Double = -45
    static let catalystTitleVerticalNudge: Double = -49

    // MARK: - Compact detection

    static func isCompact(
        containerWidth: Double,
        horizontalSizeClassIsCompact: Bool? = nil
    ) -> Bool {
        if horizontalSizeClassIsCompact == true { return true }
        return containerWidth < compactWidthThreshold
    }

    static func horizontalMargin(
        containerWidth: Double,
        horizontalSizeClassIsCompact: Bool? = nil
    ) -> Double {
        isCompact(
            containerWidth: containerWidth,
            horizontalSizeClassIsCompact: horizontalSizeClassIsCompact
        ) ? compactHorizontalMargin : regularHorizontalMargin
    }

    // MARK: - Dashboard columns

    /// Number of equal-width device-card columns that fit without overflow.
    /// Compact layouts prefer exactly two columns while preserving the
    /// compact minimum. Regular layouts keep the wider Catalyst/iPad policy.
    static func dashboardColumnCount(
        containerWidth: Double,
        horizontalSizeClassIsCompact: Bool? = nil
    ) -> Int {
        let compact = isCompact(
            containerWidth: containerWidth,
            horizontalSizeClassIsCompact: horizontalSizeClassIsCompact
        )
        let margin = horizontalMargin(
            containerWidth: containerWidth,
            horizontalSizeClassIsCompact: horizontalSizeClassIsCompact
        )
        let available = max(0, containerWidth - margin * 2)
        if compact {
            let twoColumnMinimum = compactCardMinimumWidth * 2 + compactCardSpacing
            return available >= twoColumnMinimum ? 2 : 1
        }
        guard available >= cardMinimumWidth else { return 1 }
        let count = Int((available + cardSpacing) / (cardMinimumWidth + cardSpacing))
        return max(1, count)
    }

    /// Actual card width for a given column count. Never exceeds the
    /// container minus safe horizontal margins.
    static func dashboardCardWidth(
        containerWidth: Double,
        columnCount: Int,
        horizontalSizeClassIsCompact: Bool? = nil
    ) -> Double {
        let margin = horizontalMargin(
            containerWidth: containerWidth,
            horizontalSizeClassIsCompact: horizontalSizeClassIsCompact
        )
        let available = max(0, containerWidth - margin * 2)
        guard columnCount > 1 else { return available }
        let spacing = isCompact(
            containerWidth: containerWidth,
            horizontalSizeClassIsCompact: horizontalSizeClassIsCompact
        ) ? compactCardSpacing : cardSpacing
        return (available - Double(columnCount - 1) * spacing) / Double(columnCount)
    }

    /// Convenience: card width for the policy-selected column count.
    static func dashboardCardWidth(
        containerWidth: Double,
        horizontalSizeClassIsCompact: Bool? = nil
    ) -> Double {
        dashboardCardWidth(
            containerWidth: containerWidth,
            columnCount: dashboardColumnCount(
                containerWidth: containerWidth,
                horizontalSizeClassIsCompact: horizontalSizeClassIsCompact
            ),
            horizontalSizeClassIsCompact: horizontalSizeClassIsCompact
        )
    }

    // MARK: - Modals and content caps

    /// Safe maximum content width: no fixed-width child may exceed this.
    static func safeMaxContentWidth(
        containerWidth: Double,
        horizontalSizeClassIsCompact: Bool? = nil
    ) -> Double {
        let margin = horizontalMargin(
            containerWidth: containerWidth,
            horizontalSizeClassIsCompact: horizontalSizeClassIsCompact
        )
        return max(0, containerWidth - margin * 2)
    }

    /// Clamps a regular-width modal cap so it never exceeds the container
    /// minus safe horizontal margins. On regular widths the proposed cap is
    /// returned unchanged; on compact widths it shrinks to fit.
    static func modalContentWidth(
        proposedWidth: Double,
        containerWidth: Double,
        horizontalSizeClassIsCompact: Bool? = nil
    ) -> Double {
        min(proposedWidth, safeMaxContentWidth(
            containerWidth: containerWidth,
            horizontalSizeClassIsCompact: horizontalSizeClassIsCompact
        ))
    }

    /// Compact layouts use native sheet presentation; regular layouts keep
    /// the existing centered Catalyst-style overlay.
    static func usesNativeSheet(
        containerWidth: Double,
        horizontalSizeClassIsCompact: Bool? = nil
    ) -> Bool {
        isCompact(
            containerWidth: containerWidth,
            horizontalSizeClassIsCompact: horizontalSizeClassIsCompact
        )
    }

    // MARK: - Catalyst chrome

    /// Only Catalyst uses the floating product-title/settings geometry with
    /// negative calibration offsets. iPhone/iPad use native navigation and
    /// toolbars with zero offset.
    static func usesCatalystFloatingChrome(isCatalyst: Bool) -> Bool {
        isCatalyst
    }

    static func settingsHorizontalNudge(isCatalyst: Bool) -> Double {
        isCatalyst ? catalystSettingsHorizontalNudge : 0
    }

    static func settingsVerticalNudge(isCatalyst: Bool) -> Double {
        isCatalyst ? catalystSettingsVerticalNudge : 0
    }

    static func titleVerticalNudge(isCatalyst: Bool) -> Double {
        isCatalyst ? catalystTitleVerticalNudge : 0
    }

    // MARK: - Room header layout

    enum RoomHeaderControlLayout: Equatable {
        /// Title, Scenes button, shortcut chips, and light controls share one
        /// row (regular widths only).
        case inline
        /// Controls wrap into deliberate rows or a bounded horizontal scroll
        /// so compact widths never compress labels into unreadable controls.
        case stacked
    }

    static func roomHeaderControlLayout(
        containerWidth: Double,
        horizontalSizeClassIsCompact: Bool? = nil
    ) -> RoomHeaderControlLayout {
        isCompact(
            containerWidth: containerWidth,
            horizontalSizeClassIsCompact: horizontalSizeClassIsCompact
        ) ? .stacked : .inline
    }
}
