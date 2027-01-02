import SwiftUI

/// Shared by the native setup dialogs and the bundled Mahjong setup sheet.
enum SetupTokens {
    static let detailSize: CGFloat = 13
    static let disclosureOffset: CGFloat = 8.4
    static let titleInset: CGFloat = 48
    static let ruleBlock: CGFloat = 76
    static let rulesLimit: CGFloat = 592
    static let rulesBase: CGFloat = 276
    static let editSheetHeight: CGFloat = 410
    static let rosterSheetHeight: CGFloat = 460
    static let optionsHeight: CGFloat = 510
    static let collapsedOptionsHeight: CGFloat = 232
    static let tennisOptionsWidth: CGFloat = 260
    static let matchOptionsWidth: CGFloat = 244
    static let rulesHeading = Font.system(size: Theme.fontBody1, weight: SetupTextWeight.bold.fontWeight)
    static let rulesSubheading = Font.system(size: Theme.fontBody2, weight: SetupTextWeight.bold.fontWeight)
    static let exampleScore = Font.system(size: 19, weight: SetupTextWeight.semibold.fontWeight)
    static let swatchMinHeight: CGFloat = 56
    static let previewCellHeight: CGFloat = 28
    static let paletteScore = Font.system(size: 17, weight: SetupTextWeight.medium.fontWeight, design: .rounded)
    static let systemRowStrong = Font.subheadline.bold()
    static let timerValue = Font.system(size: 34, weight: .bold, design: .rounded)
    static let systemHeadline = Font.headline
    static let micro = Font.system(size: 10, weight: SetupTextWeight.regular.fontWeight)
    static let microBadge = Font.system(size: 10, weight: SetupTextWeight.semibold.fontWeight)
    static let smallNote = Font.system(size: 11, weight: SetupTextWeight.regular.fontWeight)
    static let chevron = Font.system(size: 11, weight: SetupTextWeight.semibold.fontWeight)
    static let smallMark = Font.system(size: 11, weight: SetupTextWeight.bold.fontWeight)
    static let caption = Font.system(size: Theme.fontCaption, weight: SetupTextWeight.regular.fontWeight)
    static let captionSelected = Font.system(size: Theme.fontCaption, weight: SetupTextWeight.medium.fontWeight)
    static let captionEmphasis = Font.system(size: Theme.fontCaption, weight: SetupTextWeight.semibold.fontWeight)
    static let detail = Font.system(size: detailSize, weight: SetupTextWeight.regular.fontWeight)
    static let detailSelected = Font.system(size: detailSize, weight: SetupTextWeight.medium.fontWeight)
    static let detailEmphasis = Font.system(size: detailSize, weight: SetupTextWeight.semibold.fontWeight)
    static let detailStrong = Font.system(size: detailSize, weight: SetupTextWeight.bold.fontWeight)
    static let label = SetupDialogFieldMetrics.labelFont
    static let selectedChoice = SetupDialogFieldMetrics.choiceFont(selected: true)
    static let section = Font.system(size: Theme.fontBody2, weight: SetupTextWeight.semibold.fontWeight)
    static let row = Font.system(size: 15, weight: SetupTextWeight.regular.fontWeight)
    static let rowTitle = Font.system(size: 15, weight: SetupTextWeight.medium.fontWeight)
    static let disclosure = Font.system(size: 15, weight: SetupTextWeight.semibold.fontWeight)
    static let input = Font.system(size: Theme.fontBody1, weight: SetupTextWeight.regular.fontWeight)
    static let inputEmphasis = Font.system(size: Theme.fontBody1, weight: SetupTextWeight.medium.fontWeight)
    static let primaryAction = SetupDialogActionMetrics.confirmFont
    static let index = Font.system(size: Theme.fontBody1, weight: SetupTextWeight.bold.fontWeight)
    static let largeSymbol = Font.system(size: Theme.fontH5, weight: SetupTextWeight.medium.fontWeight)
    static let icon = Font.system(size: Theme.fontH4, weight: SetupTextWeight.regular.fontWeight)
    static let largeTitle = Font.system(size: Theme.fontH4, weight: SetupTextWeight.semibold.fontWeight)
    static let largeValue = Font.system(size: 22, weight: SetupTextWeight.medium.fontWeight)
    static let smallUnit = Font.system(size: 11, weight: SetupTextWeight.medium.fontWeight)
    static let title = Font.system(size: SetupDialogHeaderMetrics.titleFontSize, weight: SetupTextWeight.medium.fontWeight)
    static let featureIcon = Font.system(size: 22)
    static let voiceIcon = Font.system(size: Theme.fontH3)
    static let systemCaption = Font.caption
    static let systemDetail = Font.footnote
    static let systemRow = Font.subheadline

    static let hairline: CGFloat = 0.5
    static let tightFit: CGFloat = 0.7
    static let numberFit: CGFloat = 0.72
    static let compactFit: CGFloat = 0.75
    static let labelFit: CGFloat = 0.8
    static let outline: CGFloat = 0.8
    static let titleFit: CGFloat = 0.85
    static let lineRadius: CGFloat = 1
    static let dividerHeight: CGFloat = 1
    static let border: CGFloat = 1
    static let ballOutline: CGFloat = 1.2
    static let activeBorder: CGFloat = 1.5
    static let tight: CGFloat = Theme.Inset.tight
    static let indicatorWidth: CGFloat = 2
    static let selectionBorder: CGFloat = 2
    static let mini: CGFloat = Theme.Inset.mini
    static let compact: CGFloat = Theme.Inset.compact
    static let small: CGFloat = Theme.Inset.small
    static let teamDot: CGFloat = 7
    static let stepRadius: CGFloat = 9
    static let sideDot: CGFloat = 9
    static let choiceRadius: CGFloat = 10
    static let controlInset: CGFloat = Theme.Inset.control
    static let badgeInset: CGFloat = Theme.Inset.badge
    static let sectionInset: CGFloat = Theme.Inset.section
    static let accessoryIcon: CGFloat = 14
    static let fieldInset: CGFloat = Theme.Inset.field
    static let featureRadius: CGFloat = 14
    static let largeInset: CGFloat = Theme.Inset.large
    static let indicatorHeight: CGFloat = 18
    static let blockGap: CGFloat = Theme.Inset.block
    static let compactBadge: CGFloat = 22
    static let smallBadge: CGFloat = 26
    static let badge: CGFloat = 28
    static let iconColumn: CGFloat = 28
    static let shadowBlur: CGFloat = 28
    static let accessory: CGFloat = 32
    static let smallControl: CGFloat = 34
    static let compactControl: CGFloat = 36
    static let controlColumn: CGFloat = 36
    static let stepperWidth: CGFloat = 37
    static let inlineControl: CGFloat = 38
    static let participantIndex: CGFloat = 42
    static let scoreStepWidth: CGFloat = 43
    static let tallField: CGFloat = 46
    static let toolWidth: CGFloat = 50
    static let ballHeight: CGFloat = 54
    static let largeRow: CGFloat = 62
    static let numberInput: CGFloat = 64
    static let inlineValue: CGFloat = 68
    static let featureHeight: CGFloat = 74
    static let compactInput: CGFloat = 80
    static let valueWidth: CGFloat = 88
    static let actionsEstimate: CGFloat = 88
    static let cancelWidth: CGFloat = 100
    static let wideInput: CGFloat = 116
    static let minList: CGFloat = 144
    static let pickerWidth: CGFloat = 170
    static let helpHeight: CGFloat = 206
    static let maxList: CGFloat = 260
    static let detailWidth: CGFloat = 268
    static let popoverWidth: CGFloat = 280
    static let helpBubbleIdealWidth: CGFloat = 250
    static let helpBubbleMaxWidth: CGFloat = 270
    static let rulesWidth: CGFloat = 284
    static let scrollLimit: CGFloat = 300
    static let extendedList: CGFloat = 420
    static let maxHeight: CGFloat = 680

    static let disabled = 0.4
    static let dimmed = 0.55
    static let busy = 0.7
    static let unavailable = 0.38
    static let indexBackground = Theme.adaptive(Theme.primary, Color(hex: "2E7D32"))
    static let teamRed = Color(hex: "C62828")
    static let teamBlue = Color(hex: "007AFF")
    static let ballRed = Color(hex: "ED4751")
    static let ballBlue = Color(hex: "1875EA")
    static let premiumText = Color(hex: "765117")
    static let premiumFill = Color(hex: "FFE3A2")
    static let warning = Theme.warningText
    static let ballStroke = Theme.Billiards.ballNumber.opacity(0.55)
    static let nineOutline = Color.black.opacity(0.32)
    static let scrim = Theme.black.opacity(0.48)
    static let shadow = Theme.black.opacity(0.28)
    static let subtleFill = Color.primary.opacity(0.06)
    static let startFill = Theme.primary.opacity(0.78)
    static let featureFill = Theme.primary.opacity(0.12)
    static let ballFill = Theme.primary.opacity(0.18)
    static let featureBorder = Theme.textSecondary.opacity(0.24)
    static let previewBackgroundOpacity = 0.15
    static let paletteOutline = Theme.textSecondary.opacity(0.25)
    static let subtleBorder = Theme.textSecondary.opacity(0.3)
    static let disabledText = Theme.textSecondary.opacity(0.5)
    static let softSurface = Theme.surface.opacity(0.5)
    static let mutedOnAccent = Theme.textOnPrimary.opacity(0.7)
    static let detailOnAccent = Theme.textOnPrimary.opacity(0.88)
}

/// A single mapping for the SwiftUI and WKWebView renderers.
enum SetupTextWeight: Int, CaseIterable {
    case regular = 400, medium = 500, semibold = 600, bold = 700

    var fontWeight: Font.Weight {
        switch self {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        }
    }
}
