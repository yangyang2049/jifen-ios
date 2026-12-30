import SwiftUI

// MARK: - 安卓 DisplayTypographyResolver 移植（display/ui/DisplayTypographyResolver.kt）

struct DisplayTypographyTokens {
    var score: CGFloat
    var name: CGFloat
    var sets: CGFloat
    var games: CGFloat
    var tennisSets: CGFloat
    var badge: CGFloat
    var meta: CGFloat
    var hint: CGFloat
    var labelStat: CGFloat
    var panelTopPadding: CGFloat
    var panelEdgeInset: CGFloat
}

/// 两侧和双打共用显示端缩放。队名、球员名和盘局分的取值优先级由各版式决定。
struct DisplayPanelScale {
    let isTablet: Bool
    let chrome: CGFloat
    let synchronizedName: CGFloat
    let secondary: CGFloat
    let baseFont: CGFloat
    private let secondaryCeiling: CGFloat

    init(viewport: CGSize, projection: ScoreboardExternalProjection, gameType: String) {
        let local = projection.isLocalProjection
        isTablet = min(viewport.width, viewport.height) >= 600
        chrome = local ? DisplayTypographyResolver.chromeScale(for: viewport) : 1
        synchronizedName = DisplayTypographyResolver.synchronizedNameScale(for: viewport, isLocalProjection: local)
        secondary = local ? DisplayTypographyResolver.secondaryScoreScale(for: viewport, gameType: gameType) : 1
        baseFont = DisplayTypographyResolver.projectionBaseFontScale(isLocalProjection: local)
        secondaryCeiling = DisplayTypographyResolver.projectionCeiling(160, isLocalProjection: local)
    }

    func multiplier(_ value: Double?) -> CGFloat {
        CGFloat(value ?? 1).displayClamped(isTablet ? 0.7 : 0.8, 1.5)
    }

    func secondarySize(_ size: CGFloat, multiplier: CGFloat) -> CGFloat {
        (size * multiplier * secondary * baseFont).displayClamped(18, secondaryCeiling)
    }
}

enum DisplayTypographyResolver {
    // 安卓常量（DisplayTypographyResolver.kt）
    private static let primaryScoreMax: CGFloat = 480
    private static let primaryScoreMin: CGFloat = 72
    private static let primaryScoreWidthRatio: CGFloat = 0.52
    private static let primaryScoreFontFillRatio: CGFloat = 0.85

    private static let twoSideScoreBandRatio: CGFloat = 0.52
    private static let twoSideStatsBandRatio: CGFloat = 0.12
    private static let twoSideCompactStatsBandRatio: CGFloat = 0.18

    private static let doublesNameBandRatio: CGFloat = 0.20
    private static let doublesScoreBandRatio: CGFloat = 0.50
    private static let doublesStatsBandRatio: CGFloat = 0.10

    private static let twoSideNameFontSize: CGFloat = 40
    private static let nameFontScale: CGFloat = 1.16
    private static let nameFontMin: CGFloat = 22
    private static let lhName: CGFloat = 1.2

    /// 展示端浮层缩放：短边 360 基线，最多 1.5（displayChromeScaleForViewport）。
    static func chromeScale(for viewport: CGSize) -> CGFloat {
        let shortEdge = min(viewport.width, viewport.height)
        guard shortEdge > 0 else { return 1 }
        return (shortEdge / 360).displayClamped(1, 1.5)
    }

    /// 本机投屏离观众更远，名称与局/盘分等次级文字的默认字号上调；主分已按屏幕
    /// 高度填满分数字带，不再额外放大（对齐安卓 LOCAL_PROJECTION_BASE_FONT_SCALE）。
    /// 跨设备同步显示端维持原规格。
    private static let localProjectionBaseFontScale: CGFloat = 1.08
    /// 投屏端放宽字号上限，让样式里的字号倍率在大屏上仍有余量（对齐安卓
    /// LOCAL_PROJECTION_FONT_CEILING_SCALE）。
    private static let localProjectionFontCeilingScale: CGFloat = 1.18

    static func projectionBaseFontScale(isLocalProjection: Bool) -> CGFloat {
        isLocalProjection ? localProjectionBaseFontScale : 1
    }

    static func projectionCeiling(_ maximum: CGFloat, isLocalProjection: Bool) -> CGFloat {
        isLocalProjection ? maximum * localProjectionFontCeilingScale : maximum
    }

    /// 同步显示端名称缩放：手机横屏 0.78 基线，大屏恢复到 0.9
    /// （synchronizedDisplayNameScaleForViewport；本机投屏恒为 1）。
    static func synchronizedNameScale(for viewport: CGSize, isLocalProjection: Bool) -> CGFloat {
        guard !isLocalProjection else { return 1 }
        let shortEdge = min(viewport.width, viewport.height)
        guard shortEdge > 0 else { return 0.78 }
        let progress = ((shortEdge - 360) / 360).displayClamped(0, 1)
        return 0.78 + progress * 0.12
    }

    /// 扩展屏次级分数缩放（extensionSecondaryScoreScaleForViewport）。
    static func secondaryScoreScale(for viewport: CGSize) -> CGFloat {
        guard viewport.width > 0, viewport.height > 0 else { return 1 }
        let heightProgress = ((viewport.height - 360) / 180).displayClamped(0, 1)
        let halfPanelProgress = ((viewport.width / 2 - 320) / 160).displayClamped(0, 1)
        return 1 + min(heightProgress, halfPanelProgress)
    }

    static func secondaryScoreScale(for viewport: CGSize, gameType: String) -> CGFloat {
        // 局分属于所有双边记分板的同一层级；此前乒羽网单独锁死为 1，
        // 导致同一投屏尺寸下明显小于排球。统一沿用大屏副分缩放。
        _ = gameType
        return secondaryScoreScale(for: viewport)
    }

    /// 双打姓名缩放（extensionDoublesNameScaleForViewport）。
    static func doublesNameScale(for viewport: CGSize) -> CGFloat {
        1 + (secondaryScoreScale(for: viewport) - 1) * 0.7
    }

    /// 单打投屏姓名不能明显小于同尺寸双打姓名；在大屏上从 40pt 基线
    /// 平滑提升到约 80pt，手机横屏基线保持不变。
    static func singlesNameScale(for viewport: CGSize) -> CGFloat {
        1 + (secondaryScoreScale(for: viewport) - 1) / 3
    }

    static func twoSideTokens(width: CGFloat, height: CGFloat, isPhone: Bool) -> DisplayTypographyTokens {
        let compactPhone = isPhone && height < width && height <= 500
        let statsBandRatio = compactPhone ? twoSideCompactStatsBandRatio : twoSideStatsBandRatio
        let scoreBand = height * twoSideScoreBandRatio
        let statsBand = height * statsBandRatio
        let score = primaryScoreSize(width: width, scoreBand: scoreBand, maxSize: primaryScoreMax)
        let tennisMeta = tennisMetaScoreSize(width: width, height: height)
        let sets: CGFloat = compactPhone
            ? clampRound(statsBand * 0.92, 48, 88)
            : clampRound(statsBand * 0.75, 28, 80)
        return baseTokens(
            score: score,
            name: twoSideNameFontSize,
            sets: sets,
            games: tennisMeta,
            tennisSets: tennisMeta,
            badge: clampRound(height * 0.038, 14, 30),
            meta: clampRound(height * 0.032, 12, 26),
            hint: clampRound(height * 0.028, 11, 18),
            labelStat: clampRound(statsBand * 0.68, 16, 32),
            panelTopPadding: compactPhone
                ? clampRound(height * 0.045, 16, 32)
                : clampRound(height * 0.02, 8, 20),
            panelEdgeInset: compactPhone ? clampRound(height * 0.10, 28, 52) : 0
        )
    }

    static func doublesTokens(width: CGFloat, height: CGFloat, tennisDoubles: Bool) -> DisplayTypographyTokens {
        let nameBand = height * doublesNameBandRatio
        let scoreBand = height * doublesScoreBandRatio
        let statsBand = height * doublesStatsBandRatio
        let score = primaryScoreSize(width: width, scoreBand: scoreBand, maxSize: primaryScoreMax)
        let tennisMeta = tennisMetaScoreSize(width: width, height: height)
        return baseTokens(
            score: score,
            name: clampRound(nameBand * 0.42 * nameFontScale, 24, 49),
            sets: tennisDoubles
                ? tennisMeta
                : clampRound(max(statsBand * 1.25, score * 0.42), 52, 108),
            games: tennisDoubles
                ? tennisMeta
                : clampRound(statsBand * 0.68, 22, 60),
            tennisSets: clampRound(statsBand * 0.55, 18, 44),
            badge: clampRound(height * 0.034, 14, 28),
            meta: clampRound(height * 0.030, 12, 24),
            hint: clampRound(height * 0.026, 11, 18),
            labelStat: clampRound(statsBand * 0.65, 14, 28),
            panelTopPadding: clampRound(height * 0.015, 6, 16),
            panelEdgeInset: 0
        )
    }

    static func tennisMainScoreWidth(fontSize: CGFloat) -> CGFloat {
        ScoreboardLayoutMetrics.tennisMainScoreColumnWidth(fontSize: fontSize)
    }

    static func tennisSetScoreBoxSize(fontSize: CGFloat) -> CGFloat {
        (fontSize * 1.70).displayClamped(60, 180)
    }

    private static func primaryScoreSize(width: CGFloat, scoreBand: CGFloat, maxSize: CGFloat) -> CGFloat {
        let byHeight = scoreBand * primaryScoreFontFillRatio
        let byWidth = (width / 2) * primaryScoreWidthRatio
        return clampRound(min(byHeight, byWidth), primaryScoreMin, maxSize)
    }

    /// displayTennisMetaScoreSize + tennisGamesScoreZoneBaseSize。
    private static func tennisMetaScoreSize(width: CGFloat, height: CGFloat) -> CGFloat {
        let halfPanelWidth = max(width / 2, 1)
        let quarterHeight = max(height, 1) / 4
        let mainFromHeight = quarterHeight / 1.15
        let mainFromWidth = halfPanelWidth * 0.48
        let main = min(mainFromHeight, mainFromWidth).displayClamped(80, 420)
        return (main * 0.34).displayClamped(44, 88).rounded(.up)
    }

    private static func baseTokens(
        score: CGFloat,
        name: CGFloat,
        sets: CGFloat,
        games: CGFloat,
        tennisSets: CGFloat,
        badge: CGFloat,
        meta: CGFloat,
        hint: CGFloat,
        labelStat: CGFloat,
        panelTopPadding: CGFloat,
        panelEdgeInset: CGFloat
    ) -> DisplayTypographyTokens {
        DisplayTypographyTokens(
            score: score,
            name: name,
            sets: sets,
            games: games,
            tennisSets: tennisSets,
            badge: badge,
            meta: meta,
            hint: hint,
            labelStat: labelStat,
            panelTopPadding: panelTopPadding,
            panelEdgeInset: panelEdgeInset
        )
    }

    private static func clampRound(_ value: CGFloat, _ minValue: CGFloat, _ maxValue: CGFloat) -> CGFloat {
        value.rounded().displayClamped(minValue, maxValue)
    }
}

enum DisplayServeIndicatorSizing {
    /// 同步与本机投屏按同一画布缩放，字号和平台像素密度均不影响指示尺寸。
    static func size(in viewport: CGSize) -> CGFloat {
        max(0, min(viewport.width, viewport.height)) * 0.09
    }
}

enum DisplayScoreInk {
    static let secondaryOpacity = 0.70
}

extension CGFloat {
    nonisolated func displayClamped(_ minValue: CGFloat, _ maxValue: CGFloat) -> CGFloat {
        Swift.min(Swift.max(self, minValue), maxValue)
    }
}
