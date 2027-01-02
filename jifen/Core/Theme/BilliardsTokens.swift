import ScoreCore
import SwiftUI

/// Fixed scoreboard colors are shared by the phone, projection and record views.
extension Theme {
    enum Billiards {
        static let ballNumber = Color(hex: "15171A")
        static let rail = Color(hex: "141719")
        static let selected = Color(hex: "30CE5C")
        static let selectionRing = Color(hex: "35F18F")
        static let stripe = Color(hex: "EBA017")
        static let breaker = Color(hex: "2F8542")
        static let positive = Color(hex: "83DA98")
        static let foul = Color(hex: "D64F4F")
        static let status = Color(hex: "191919")
        static let bonus = Color(hex: "FFE08A")
    }

    enum Snooker {
        static let red = Color(hex: "FF3B30")
        static let yellow = Color(hex: "FFCC00")
        static let green = Color(hex: "34C759")
        static let brown = Color(hex: "A2845E")
        static let blue = Color(hex: "0A84FF")
        static let pink = Color(hex: "FF2D55")
        static let black = Theme.black
    }

    enum NineBall {
        static let thirdPlayer = Color(hex: ScoreboardPanelColor.nineBallThird.hex)
        static let fourthPlayer = Color(hex: ScoreboardPanelColor.nineBallFourth.hex)
        static let navigationInset = Theme.sm
        static let portraitBarHeight: CGFloat = 72
        static let portraitBarPadding: CGFloat = 12
        static let fourPortraitProgressReserve: CGFloat = 28
        /// 四人竖屏底栏总高：48 按钮 + 12 上间距 + max(12, 底部安全区)，对齐鸿蒙 fourPortraitBar（inset=34 时为 94）。
        static func fourPortraitBarHeight(bottomSafeInset: CGFloat) -> CGFloat {
            ScoreboardConstants.buttonSize + portraitBarPadding + max(portraitBarPadding, bottomSafeInset)
        }
        static let statsClearance = navigationInset + ScoreboardConstants.buttonSize + Theme.xs
        static let rackTitleInset: CGFloat = 56
        static let rackHeight: CGFloat = 32
        static let statsSideInset: CGFloat = 74
        static let rackBackground = Theme.black.opacity(0.63)
        static let active = Color(hex: "133B29")
        static let handover = Color(hex: "1F3A2B")
        static let foulBackground = Color(hex: "42292B")
        static let foulText = Color(hex: "FFADA7")
        static let green = Color(hex: "28BE5E")
        static let mint = Color(hex: "8BEAAA")
        static let muted = Color(hex: "C5CBCE")
        static let negative = Color(hex: "FF9F93")
        static let gold = Color(hex: "F5C451")
        static let loss = Color(hex: "F09892")
        static let win = Color(hex: "30D158")
        static let mark = Color(hex: "4B5558")
        static let confirmed = Color(hex: "4CAF50")
        static let divider = Color(hex: "626B6D")
        static let checkBorder = Color(hex: "818B94")
        static let secondary = Color(hex: "D7DEE2")
        static let cueBall = Color(hex: "F2F4F4")
    }
}

enum PairDoublesPalette {
    static let red = Color(hex: "C62D32")
    static let blue = Color(hex: "077BEB")
    static let highlight = Color(hex: "FFE56D")
    static let highlightText = Color(hex: "202126")
    static let stripe = Theme.Billiards.stripe
    static let black = highlightText
    static let green = Theme.Billiards.selected
    static let danger = Color(hex: "FF8C85")
    static let light = Theme.Chrome.secondary
    static let card = Theme.scoreboardDialogControl
    static let surface = Theme.scoreboardDialogSurface
    static let flash = Color(hex: "FFEF94")
    static let clearanceText = Color(hex: "16743B")
    static let breakText = Color(hex: "B45309")
    static let breakFill = Color(hex: "F59E0B")
    static let breakLabel = Color(hex: "D97706")
    static let breakLive = Color(hex: "FFD54F")
    static let breakSelected = Color(hex: "FFE066")
    static let liveHint = Color(hex: "FFD18A")
    static let popup = Color(hex: "111622")
    static let darkText = Color(hex: "141720")
    static let selected = Color(hex: "193F32")
    static let selectedText = Color(hex: "8DF0B4")
    static let pickerAction = Color(hex: "198452")
    static let pickerSelection = Color(hex: "217440")
    static let pickerPanel = Color(hex: "28282A")
    static let uncalled = Color(hex: "4A292B")
    static let dangerSelection = Color(hex: "853733")
    static let dangerAccent = Color(hex: "FFACA3")
    static let loss = Color(hex: "BF3838")
    static let redMarker = Color(hex: "FF666B")
    static let blueMarker = Color(hex: "4EA9FF")
    static let redTint = Color(hex: "FF9690")
    static let blueTint = Color(hex: "8FC9FF")
    static let hint = Color(hex: "A3A6AE")
    static let label = Color(hex: "EDF0F5")
}

enum PoolRabbitPalette {
    static let boardBackground = Color(hex: "0D0F12")
    static let surface = Theme.scoreboardDialogSurface
    static let card = Theme.scoreboardDialogControl
    static let accent = Color(hex: "FFE56D")
    static let notice = Color(hex: "FFB74D")
    static let confirmGreen = Color(hex: "1F9D55")
    static let foulPreviewBg = Color(hex: "F7C443")
    static let foulPreviewText = Color(hex: "1A1A1A")
    static let danger = Color(hex: "FF8A80")
    static let light = Theme.Chrome.secondary
    static let panel = Color(hex: "111417")
    static let selectedFoul = Color(hex: "8F2D2B")
    static let foul = Color(hex: "D93838")
}
