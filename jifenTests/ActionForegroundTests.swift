import XCTest
import SwiftUI
@testable import jifen

/// 实心操作按钮前景色：红底白字、绿底白字、其余走对比度。
/// 对齐安卓 `actionForeground` + `AppActionColors`、鸿蒙 `actionTextColor` 的口径。
final class ActionForegroundTests: XCTestCase {

    func testAccentForegroundOnCardsAndSelectedControls() {
        func channels(_ color: Color, _ traits: UITraitCollection) -> [CGFloat] {
            let resolved = UIColor(color).resolvedColor(with: traits)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            XCTAssertTrue(resolved.getRed(&r, green: &g, blue: &b, alpha: &a))
            XCTAssertEqual(a, 1, accuracy: 0.001)
            return [r, g, b]
        }
        func luminance(_ rgb: [CGFloat]) -> CGFloat {
            let linear = rgb.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        }
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            let ink = luminance(channels(Theme.accentForeground, traits))
            for tile in [Theme.primary, Color(hex: "F59E0B"), Color(hex: "C62828"), Color(hex: "007AFF")] {
                let tone = luminance(channels(Theme.contrastingText(on: tile), traits))
                let base = luminance(channels(tile, traits))
                XCTAssertGreaterThanOrEqual((max(tone, base) + 0.05) / (min(tone, base) + 0.05), 4.5)
            }
            let fill = channels(Theme.primary, traits)
            for surface in [Theme.backgroundColor, Theme.appCardBackground, Theme.dialogSurfaceBackground] {
                let base = channels(surface, traits)
                let surfaceLuminance = luminance(base)
                for color in [Theme.helperText, Theme.infoText, Theme.destructiveText, Theme.warningText, Theme.goldText, Theme.positiveText] {
                    let value = luminance(channels(color, traits))
                    XCTAssertGreaterThanOrEqual(
                        (max(value, surfaceLuminance) + 0.05) / (min(value, surfaceLuminance) + 0.05),
                        4.5, "Insufficient contrast for \(color) on \(surface) in \(style)"
                    )
                }
                for opacity: CGFloat in [0, 0.12, 0.16] {
                    let bg = luminance(zip(base, fill).map { $0 * (1 - opacity) + $1 * opacity })
                    XCTAssertGreaterThanOrEqual((max(ink, bg) + 0.05) / (min(ink, bg) + 0.05), 4.5)
                }
            }
        }
    }

    private func rgb(_ hex: String) -> (CGFloat, CGFloat, CGFloat) {
        let value = Int(hex, radix: 16)!
        return (
            CGFloat((value >> 16) & 0xFF) / 255,
            CGFloat((value >> 8) & 0xFF) / 255,
            CGFloat(value & 0xFF) / 255
        )
    }

    private func foreground(_ hex: String, appearance: UIUserInterfaceStyle) -> UIColor {
        let (r, g, b) = rgb(hex)
        return Theme.actionForeground(on: UIColor(red: r, green: g, blue: b, alpha: 1), appearance: appearance)
    }

    /// 实心红底在深浅模式都用白字，即使黑字对比度更高。
    func testSolidRedActionsUseWhiteInBothAppearances() {
        for hex in ["FF3B30", "EF4444", "FF6B6B", "E5484D", "FF5252", "D32F2F", "B42318"] {
            XCTAssertEqual(foreground(hex, appearance: .light), .white, "light \(hex)")
            XCTAssertEqual(foreground(hex, appearance: .dark), .white, "dark \(hex)")
        }
    }

    /// 橙黄警告与浅红提示底不能被误判成红，仍按对比度选黑字。
    func testOrangeYellowAndPaleSurfacesKeepContrastPolicy() {
        for hex in ["FF9800", "F59E0B", "FFD600", "FFC107", "F97316", "FFE0E0"] {
            XCTAssertEqual(foreground(hex, appearance: .light), .black, "light \(hex)")
            XCTAssertEqual(foreground(hex, appearance: .dark), .black, "dark \(hex)")
        }
    }

    /// 实心绿底（品牌绿 / 成功绿）在深浅模式都用白字，不再被对比度算成黑字。
    func testSolidGreenActionsUseWhiteInBothAppearances() {
        for hex in ["4CAF50", "248A3D", "16A34A", "34C759", "30D158", "22C55E"] {
            XCTAssertEqual(foreground(hex, appearance: .light), .white, "light \(hex)")
            XCTAssertEqual(foreground(hex, appearance: .dark), .white, "dark \(hex)")
        }
    }

    /// 浅绿提示底与青色不按实心绿处理，仍走对比度。
    func testPaleGreenAndTealKeepContrastPolicy() {
        // 浅绿不属于实心绿：浅色沿用旧规则（绿主导给白字），深色按对比度给黑字。
        XCTAssertEqual(foreground("A5D6A7", appearance: .light), .white)
        XCTAssertEqual(foreground("A5D6A7", appearance: .dark), .black)
        // 青色不属于绿区：浅色沿用旧规则给白字，深色按对比度给黑字。
        XCTAssertEqual(foreground("14B8A6", appearance: .light), .white)
        XCTAssertEqual(foreground("14B8A6", appearance: .dark), .black)
    }

    /// 中性色与蓝色仍按对比度计算。
    /// 注意 `007AFF` 的黑字对比 5.23 > 白字 4.02，所以这里**本来就该是黑字**——
    /// 蓝色不在本次红底规则范围内，保持既有行为。
    func testNeutralAndBlueRetainContrast() {
        XCTAssertEqual(foreground("000000", appearance: .light), .white)
        XCTAssertEqual(foreground("FFFFFF", appearance: .light), .black)
        XCTAssertEqual(foreground("007AFF", appearance: .light), .black)
    }

    /// 判定函数本身：高饱和 + 红区色相。
    func testSolidRedPredicate() {
        let (r1, g1, b1) = rgb("FF3B30")
        XCTAssertTrue(Theme.isSolidRedAction(red: r1, green: g1, blue: b1))
        let (r2, g2, b2) = rgb("FF9800")
        XCTAssertFalse(Theme.isSolidRedAction(red: r2, green: g2, blue: b2))
        let (r3, g3, b3) = rgb("4CAF50")
        XCTAssertFalse(Theme.isSolidRedAction(red: r3, green: g3, blue: b3))
        XCTAssertTrue(Theme.isSolidGreenAction(red: r3, green: g3, blue: b3))
        let (r4, g4, b4) = rgb("14B8A6")
        XCTAssertFalse(Theme.isSolidGreenAction(red: r4, green: g4, blue: b4))
        let (r5, g5, b5) = rgb("A5D6A7")
        XCTAssertFalse(Theme.isSolidGreenAction(red: r5, green: g5, blue: b5))
    }

    /// 多行说明文案行高：换算后必须非负，且 caption/body 都落在可读范围。
    func testGroupLineHeightSpacingIsNonNegative() {
        XCTAssertGreaterThan(GroupTypography.LineHeight.captionSpacing, 0)
        XCTAssertGreaterThan(GroupTypography.LineHeight.bodySpacing, 0)
        XCTAssertLessThan(GroupTypography.LineHeight.captionSpacing, GroupTypography.LineHeight.caption)
        XCTAssertLessThan(GroupTypography.LineHeight.bodySpacing, GroupTypography.LineHeight.body)
    }
}
