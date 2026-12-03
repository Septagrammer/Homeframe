import Foundation

@main
enum AdaptivePresentationTests {
    static func main() {
        compactPortraitWidthsProduceTwoNonOverflowingColumns()
        standardIPhoneCompactCardsAreLandscapeOriented()
        accessibilityAndCatalystKeepFullWidthCards()
        wideWidthsAdmitColumnsOnlyWhenMinimumAndSpacingRemainValid()
        compactModalNeverExceedsContainerMinusMargins()
        catalystChoosesCalibratedGeometryWhileIPhoneUsesZeroOffsets()
        roomHeaderLayoutIsDeterministicAroundThreshold()
        roomBrightnessValueIsAtomicAndHasReservedWidth()
        print("AdaptivePresentationTests passed")
    }

    private static func accessibilityAndCatalystKeepFullWidthCards() {
        precondition(AdaptivePresentation.usesCompactTwoColumnCards(
            isCatalyst: false,
            isAccessibilitySize: false
        ))
        precondition(!AdaptivePresentation.usesCompactTwoColumnCards(
            isCatalyst: false,
            isAccessibilitySize: true
        ))
        precondition(!AdaptivePresentation.usesCompactTwoColumnCards(
            isCatalyst: true,
            isAccessibilitySize: false
        ))
    }

    private static func standardIPhoneCompactCardsAreLandscapeOriented() {
        precondition(AdaptivePresentation.compactCardHeight == 100)
        let cardWidth = AdaptivePresentation.dashboardCardWidth(
            containerWidth: 402,
            horizontalSizeClassIsCompact: true
        )
        precondition(
            AdaptivePresentation.compactCardHeight < cardWidth,
            "standard iPhone compact cards must be wider than they are tall"
        )
    }

    private static func compactPortraitWidthsProduceTwoNonOverflowingColumns() {
        for width in [320.0, 375.0, 390.0, 430.0] {
            let count = AdaptivePresentation.dashboardColumnCount(
                containerWidth: width,
                horizontalSizeClassIsCompact: true
            )
            precondition(count == 2, "width \(width) must use two columns, got \(count)")
            let cardWidth = AdaptivePresentation.dashboardCardWidth(
                containerWidth: width,
                horizontalSizeClassIsCompact: true
            )
            let maxWidth = AdaptivePresentation.safeMaxContentWidth(
                containerWidth: width,
                horizontalSizeClassIsCompact: true
            )
            precondition(
                cardWidth <= maxWidth + 0.001,
                "width \(width): card \(cardWidth) exceeds safe max \(maxWidth)"
            )
            precondition(
                cardWidth + 0.001 >= AdaptivePresentation.compactCardMinimumWidth,
                "width \(width): compact card \(cardWidth) below minimum"
            )
            // Same result from width alone (no size class), since all are
            // below the compact threshold.
            precondition(
                AdaptivePresentation.dashboardColumnCount(containerWidth: width) == 2,
                "width \(width) must stay two-column without a size class"
            )
        }

        // Compact presentations remain deliberately capped at two columns,
        // even inside an unusually wide Stage Manager container.
        precondition(
            AdaptivePresentation.dashboardColumnCount(
                containerWidth: 1_024,
                horizontalSizeClassIsCompact: true
            ) == 2,
            "compact size class must use exactly two dashboard columns"
        )

        precondition(
            AdaptivePresentation.dashboardColumnCount(
                containerWidth: 300,
                horizontalSizeClassIsCompact: true
            ) == 1,
            "an undersized viewport must fall back to one safe column"
        )
    }

    private static func wideWidthsAdmitColumnsOnlyWhenMinimumAndSpacingRemainValid() {
        // Narrow regular containers near the threshold still collapse to one
        // column instead of squeezing two cards below the minimum.
        let narrowCount = AdaptivePresentation.dashboardColumnCount(containerWidth: 600)
        precondition(narrowCount == 1, "600pt must stay single-column, got \(narrowCount)")

        // Wide landscape/iPad widths admit more columns, but every card keeps
        // at least the documented minimum width and spacing.
        for width in [800.0, 1024.0, 1280.0] {
            let count = AdaptivePresentation.dashboardColumnCount(containerWidth: width)
            precondition(count >= 2, "width \(width) should admit 2+ columns, got \(count)")
            let cardWidth = AdaptivePresentation.dashboardCardWidth(
                containerWidth: width,
                columnCount: count
            )
            precondition(
                cardWidth + 0.001 >= AdaptivePresentation.cardMinimumWidth,
                "width \(width): card \(cardWidth) below minimum"
            )
            let available = width - AdaptivePresentation.regularHorizontalMargin * 2
            let reconstructed = cardWidth * Double(count)
                + AdaptivePresentation.cardSpacing * Double(count - 1)
            precondition(
                abs(reconstructed - available) < 0.5,
                "width \(width): columns must exactly fill available width"
            )
        }

        // Admitting one more column must never be valid when the minimum no
        // longer fits: verify the boundary explicitly.
        let justFitsTwo = 2 * AdaptivePresentation.cardMinimumWidth
            + AdaptivePresentation.cardSpacing
            + AdaptivePresentation.regularHorizontalMargin * 2
        precondition(
            AdaptivePresentation.dashboardColumnCount(containerWidth: justFitsTwo) >= 2,
            "boundary \(justFitsTwo) should fit two cards"
        )
        precondition(
            AdaptivePresentation.dashboardColumnCount(containerWidth: justFitsTwo - 1) == 1,
            "one point narrower must fall back to one column"
        )
    }

    private static func compactModalNeverExceedsContainerMinusMargins() {
        // Original fixed-width failure case: a 620pt scene library inside an
        // iPhone 390pt viewport must shrink to the safe content width.
        let compactWidth = AdaptivePresentation.modalContentWidth(
            proposedWidth: AdaptivePresentation.sceneLibraryModalWidth,
            containerWidth: 390,
            horizontalSizeClassIsCompact: true
        )
        let compactMax = AdaptivePresentation.safeMaxContentWidth(
            containerWidth: 390,
            horizontalSizeClassIsCompact: true
        )
        precondition(
            compactWidth <= compactMax + 0.001,
            "compact modal \(compactWidth) exceeds safe max \(compactMax)"
        )
        precondition(
            compactWidth == 390 - AdaptivePresentation.compactHorizontalMargin * 2,
            "compact modal must fill container minus margins, got \(compactWidth)"
        )

        // Same failure shape for the other historical fixed widths.
        for proposed in [
            AdaptivePresentation.deviceDetailsModalWidth,
            AdaptivePresentation.settingsModalWidth,
        ] {
            let clamped = AdaptivePresentation.modalContentWidth(
                proposedWidth: proposed,
                containerWidth: 320,
                horizontalSizeClassIsCompact: true
            )
            precondition(
                clamped <= 320 - AdaptivePresentation.compactHorizontalMargin * 2 + 0.001,
                "proposed \(proposed) overflows 320pt viewport"
            )
        }

        // Distinct valid regular-width case: a wide container keeps the
        // proposed cap unchanged instead of stretching full-width.
        let regularWidth = AdaptivePresentation.modalContentWidth(
            proposedWidth: AdaptivePresentation.sceneLibraryModalWidth,
            containerWidth: 1024
        )
        precondition(
            regularWidth == AdaptivePresentation.sceneLibraryModalWidth,
            "regular modal must keep 620pt cap, got \(regularWidth)"
        )
    }

    private static func catalystChoosesCalibratedGeometryWhileIPhoneUsesZeroOffsets() {
        precondition(
            AdaptivePresentation.usesCatalystFloatingChrome(isCatalyst: true),
            "Catalyst must use floating title/settings geometry"
        )
        precondition(
            !AdaptivePresentation.usesCatalystFloatingChrome(isCatalyst: false),
            "iPhone must not use Catalyst floating geometry"
        )
        precondition(
            AdaptivePresentation.settingsVerticalNudge(isCatalyst: true) == -45,
            "Catalyst settings vertical calibration must stay -45"
        )
        precondition(
            AdaptivePresentation.titleVerticalNudge(isCatalyst: true) == -49,
            "Catalyst title calibration must stay -49"
        )
        precondition(
            AdaptivePresentation.settingsVerticalNudge(isCatalyst: false) == 0,
            "iPhone must not use negative Catalyst offsets"
        )
        precondition(
            AdaptivePresentation.titleVerticalNudge(isCatalyst: false) == 0,
            "iPhone title must not use negative Catalyst offsets"
        )
        precondition(
            AdaptivePresentation.settingsHorizontalNudge(isCatalyst: false) == 0,
            "iPhone settings must not use Catalyst horizontal nudge"
        )
    }

    private static func roomHeaderLayoutIsDeterministicAroundThreshold() {
        precondition(
            AdaptivePresentation.roomHeaderControlLayout(containerWidth: 390) == .stacked,
            "compact room header must stack controls"
        )
        precondition(
            AdaptivePresentation.roomHeaderControlLayout(containerWidth: 1024) == .inline,
            "regular room header must stay inline"
        )
        // Deterministic at the boundary from both directions.
        precondition(
            AdaptivePresentation.roomHeaderControlLayout(
                containerWidth: AdaptivePresentation.compactWidthThreshold - 1
            ) == .stacked
        )
        precondition(
            AdaptivePresentation.roomHeaderControlLayout(
                containerWidth: AdaptivePresentation.compactWidthThreshold
            ) == .inline
        )
        // An explicit compact size class forces stacked layout even for a
        // wide container, matching SwiftUI environment behaviour.
        precondition(
            AdaptivePresentation.roomHeaderControlLayout(
                containerWidth: 1024,
                horizontalSizeClassIsCompact: true
            ) == .stacked
        )
    }

    private static func roomBrightnessValueIsAtomicAndHasReservedWidth() {
        precondition(AdaptivePresentation.roomBrightnessValueMinimumWidth >= 40)
        for (brightness, expected) in [(0.0, "0%"), (99.4, "99%"), (99.5, "100%"), (100.0, "100%")] {
            let value = AdaptivePresentation.roomBrightnessValueText(brightness)
            precondition(value == expected)
            precondition(!value.contains(where: \Character.isWhitespace))
        }
    }
}
