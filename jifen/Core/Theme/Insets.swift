import CoreGraphics

extension Theme {
    /// Intermediate insets retain the existing measurements between xs, sm, spacing, padding and lg.
    enum Inset {
        static let fine: CGFloat = 1
        static let tight: CGFloat = 2
        static let mini: CGFloat = 3
        static let compact: CGFloat = 5
        static let small: CGFloat = 6
        static let chip: CGFloat = 7
        static let row: CGFloat = 9
        static let control: CGFloat = 10
        static let badge: CGFloat = 11
        static let section: CGFloat = 13
        static let field: CGFloat = 14
        static let button: CGFloat = 15
        static let panelBottom: CGFloat = 17
        static let large: CGFloat = 18
        static let header: CGFloat = 19
        static let block: CGFloat = 20
        static let action: CGFloat = 22
        static let title: CGFloat = 26
        static let panel: CGFloat = 28
        static let wideControl: CGFloat = 30
        static let wide: CGFloat = 32

        // Clearances for fixed controls and overlays.
        static let hero: CGFloat = 34
        static let neutralBalls: CGFloat = 36
        static let matchEndAction: CGFloat = 38
        static let widePanel: CGFloat = 40
        static let leadingIcon: CGFloat = 44
        static let snookerAction: CGFloat = 46
        static let compactFootballControls: CGFloat = 47
        static let footer: CGFloat = 48
        static let closeButton: CGFloat = 52
        static let footballControls: CGFloat = 56
        static let rabbitControls: CGFloat = 60
        static let photo: CGFloat = 64
        static let basketballInner: CGFloat = 66
        static let controls: CGFloat = 72
        static let footballAction: CGFloat = 78
        static let archeryHeader: CGFloat = 80
        static let bottomActions: CGFloat = 88
        static let toastClearance: CGFloat = 76
    }
}
