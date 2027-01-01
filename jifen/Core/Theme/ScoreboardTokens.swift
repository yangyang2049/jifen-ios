import SwiftUI

/// Fixed colors for custom surfaces. Use adaptive Theme text and surfaces for system dialogs.
extension Theme {
    enum Mahjong {
        static let tile = Color(hex: "7C4A27")
        static let tileShade = Color(hex: "5C351B")
        static let negativeText = Color(hex: "FFB1AB")
        static let roomBackground = Color(hex: "111416")
        static let roomToastSurface = Color(hex: "252627")
    }

    enum Chrome {
        static let control = Theme.black.opacity(0.25)
        static let badge = Theme.black.opacity(0.35)
        static let shadow = badge
        static let ballShade = badge
        static let secondary = Color(hex: "C7C7CC")
        static let menuSurface = Color(hex: "202124")
        static let disabled = Color(hex: "48484A")
        static let highlight = Color(hex: "F7C948")
        static let selection = Color(hex: "34C759")
        static let serving = Color(hex: "30D158")
        static let photoLabel = Color(hex: "111111")
        static let trainingLabel = Color(hex: "242428")
        static let dangerSurface = Color(hex: "493335")
        static let dangerText = Color(hex: "FF948D")
        static let shareText = Color(hex: "A2EDBB")
        static let shareSurface = Color(hex: "244936")
        static let voiceStatusForeground = Color(hex: "42EE9B")
        static let voiceStatusSurface = Color(hex: "155E46")
        static let resultWarning = Color(hex: "FF6961")
        static let winner = Theme.Chrome.selection
    }

    enum Profile {
        static let players = Color(hex: "2275CF")
        static let places = Color(hex: "4F46E5")
        static let whistle = Color(hex: "FF3B30")
        static let badgeText = Color(hex: "3A3A3C")
    }

    enum CoScoring {
        static let background = Color(hex: "071017")
        static let action = Color(hex: "176646")
        static let actionOnDark = Theme.Chrome.selection
        static let connected = Color(hex: "87DDA6")
        static let pending = Color(hex: "FFD166")
        static let destructive = Color(hex: "FF453A")
        static let syncEntry = Color(hex: "22C55E")
        static let pendingReview = Color(hex: "B45309")
    }

    enum Basketball {
        static let clockStart = Theme.primary
        static let clockPause = Theme.textOnPrimary.opacity(0.14)
        static let center = Color(hex: "111827")
        static let overtime = Color(hex: "7C3AED")
        static let warning = Color(hex: "FACC15")
        static let expired = Color(hex: "EF4444")
        static let timeoutWarning = Color(hex: "F0883E")
        static let signalActive = Color(hex: "245D45")
        static let signalBorder = Color(hex: "76D5AB")
        static let expiredText = Color(hex: "FECACA")
        static let expiredSurface = Color(hex: "641F26")
    }

    enum Archery {
        static let left = Color(hex: "DC143C")
        static let right = Color(hex: "1E90FF")
        static let nextArrow = Color(hex: "FFE56D")
    }

    enum Football {
        static let cardButton = Color(hex: "101725")
        static let controlPanel = Color(hex: "101826")
        static let prompt = Color(hex: "0C1813")
        static let extraTimeTitle = Color(hex: "FFE4B5")
        static let extraTime = Color(hex: "F59E0B")
        static let secondHalfTitle = Color(hex: "DDF5FF")
        static let secondHalf = Color(hex: "38BDF8")
        static let firstHalf = Color(hex: "22C55E")
        static let penalties = Color(hex: "F97316")
        static let notice = Color(hex: "FFD166")
        static let warning = Color(hex: "FF6B6B")
        static let action = Color(hex: "287B53")
        static let redCard = Color(hex: "EB575D")
        static let yellowCard = Color(hex: "F3C94F")
        static let input = Color(hex: "19191B")
        static let selected = Color(hex: "204435")
        static let activeEntry = Color(hex: "1A372B")
        static let picked = Color(hex: "2C6446")
        static let pickedBorder = Color(hex: "76E8A2")
        static let keypad = Color(hex: "303436")
        static let keyAction = Color(hex: "325C49")
        static let keyBorder = Color(hex: "528369")
        static let leftText = Color(hex: "FF938C")
        static let rightText = Color(hex: "7FC2FF")
        static let hint = Color(hex: "B3D0BF")
        static let activeText = Color(hex: "B3FFCA")
        static let destructive = Color(hex: "C62828")
    }
}
