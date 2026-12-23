import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// Renders the dated membership posters at their exact 1240px artwork size.
/// The QR payload only contains the public download URL (no identity data).
@MainActor
enum LifetimePosterRenderer {
    static let dailySize = CGSize(width: 1240, height: 1804)
    static let promoSize = CGSize(width: 1240, height: 1788)
    private static let ciContext = CIContext()
    private static let quietZoneModules = 4

    static func renderDaily(picks: [LifetimePosterProject]) -> UIImage? {
        guard let frame = UIImage(named: "vip_daily_frame") else { return nil }
        let size = dailySize
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            drawGradient(in: context, size: size, top: UIColor(hex: 0xF8FAFF), bottom: UIColor(hex: 0xEBF2FA))
            frame.draw(in: CGRect(origin: .zero, size: size))
            drawDownloadQR(in: context, promo: false)
            drawHeadline(in: context, frame: frame, headline: LifetimePosterPolicy.headline(picks: picks))
            if let first = picks.first {
                drawBoard(in: context, scores: LifetimePosterPolicy.sampleScore(for: first.game))
            }
            for (index, pick) in picks.prefix(2).enumerated() {
                guard let icon = UIImage(named: pick.assetName) else { continue }
                context.saveGState()
                context.translateBy(x: index == 0 ? 182 : 1058, y: index == 0 ? 932 : 520)
                context.rotate(by: (index == 0 ? -14.0 : 12.0) * .pi / 180)
                icon.draw(in: CGRect(x: -128, y: -128, width: 256, height: 256))
                context.restoreGState()
            }
        }
    }

    /// The dated artwork bakes in the HarmonyOS price `¥20.27`. iOS StoreKit quotes
    /// `¥20.00`, so the whole price row is covered and repainted from the quote.
    static func renderNewYear(price: String, regular: String? = nil) -> UIImage? {
        guard let frame = UIImage(named: "vip_new_year_poster") else { return nil }
        let size = promoSize
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            drawGradient(in: context, size: size, top: UIColor(hex: 0xFFF5E3), bottom: UIColor(hex: 0xFFDED0))
            frame.draw(in: CGRect(origin: .zero, size: size))
            drawPriceRow(in: context, frame: frame, price: price, regular: regular)
            drawDownloadQR(in: context, promo: true)
        }
    }

    static func render(promo: Bool, picks: [LifetimePosterProject], price: String = "", regular: String? = nil) -> UIImage? {
        promo ? renderNewYear(price: price, regular: regular) : renderDaily(picks: picks)
    }

    /// Covers the baked-in price (current + previous price) with the adjacent flat
    /// background and redraws the StoreKit quote in the artwork's typography.
    private static func drawPriceRow(in context: CGContext, frame: UIImage, price: String, regular: String?) {
        let cover = CGRect(x: 290, y: 1056, width: 660, height: 158)
        if let cgFrame = frame.cgImage,
           let strip = cgFrame.cropping(to: CGRect(x: 220, y: 1056, width: 60, height: 158)) {
            context.saveGState()
            context.interpolationQuality = .low
            UIImage(cgImage: strip).draw(in: cover)
            context.restoreGState()
        } else {
            context.saveGState()
            context.setFillColor(UIColor(hex: 0xFFE6D6).cgColor)
            context.fill(cover)
            context.restoreGState()
        }

        let trimmed = price.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let split = trimmed.firstIndex(where: { $0.isNumber }) ?? trimmed.startIndex
        let symbol = String(trimmed[..<split])
        let amount = String(trimmed[split...])
        let red = UIColor(hex: 0xD32F2F)
        let amountFont = UIFont.systemFont(ofSize: 178, weight: .bold)
        let symbolFont = UIFont.systemFont(ofSize: 112, weight: .bold)
        let regularFont = UIFont.systemFont(ofSize: 56, weight: .regular)
        let regularColor = UIColor(hex: 0x987D7A)

        let symbolAttrs: [NSAttributedString.Key: Any] = [.font: symbolFont, .foregroundColor: red]
        let amountAttrs: [NSAttributedString.Key: Any] = [.font: amountFont, .foregroundColor: red]
        let regularText = (regular ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let regularAttrs: [NSAttributedString.Key: Any] = [
            .font: regularFont,
            .foregroundColor: regularColor,
            .strikethroughStyle: NSUnderlineStyle.single.rawValue,
            .strikethroughColor: regularColor
        ]

        let symbolWidth = symbol.isEmpty ? 0 : (symbol as NSString).size(withAttributes: symbolAttrs).width
        let symbolGap: CGFloat = symbol.isEmpty ? 0 : 10
        let amountWidth = (amount as NSString).size(withAttributes: amountAttrs).width
        let regularGap: CGFloat = regularText.isEmpty ? 0 : 33
        let regularWidth = regularText.isEmpty ? 0 : (regularText as NSString).size(withAttributes: regularAttrs).width
        let total = symbolWidth + symbolGap + amountWidth + regularGap + regularWidth
        var x = 620 - total / 2

        // Both price texts share the baseline of the original artwork row.
        let baseline: CGFloat = 1137 + amountFont.capHeight / 2
        if !symbol.isEmpty {
            (symbol as NSString).draw(at: CGPoint(x: x, y: baseline - symbolFont.ascender), withAttributes: symbolAttrs)
            x += symbolWidth + symbolGap
        }
        (amount as NSString).draw(at: CGPoint(x: x, y: baseline - amountFont.ascender), withAttributes: amountAttrs)
        x += amountWidth + regularGap
        if !regularText.isEmpty {
            (regularText as NSString).draw(at: CGPoint(x: x, y: 1201 - regularFont.ascender), withAttributes: regularAttrs)
        }
    }

    /// Downscaled JPEG used by tests to prove the QR survives the export pipeline.
    static func jpeg(_ image: UIImage, width: CGFloat, quality: CGFloat = 0.8) -> Data? {
        let scale = width / max(1, image.size.width)
        let target = CGSize(width: width, height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: quality)
    }

    static func qrImage(message: String, pixelSize: CGFloat) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(message.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let moduleCount = Int(output.extent.width.rounded())
        let totalModules = moduleCount + quietZoneModules * 2
        let pixelsPerModule = max(1, Int(pixelSize) / totalModules)
        let transformed = output.transformed(
            by: CGAffineTransform(scaleX: CGFloat(pixelsPerModule), y: CGFloat(pixelsPerModule))
        )
        guard let code = ciContext.createCGImage(transformed, from: transformed.extent) else { return nil }
        let codePixels = CGFloat(moduleCount * pixelsPerModule)
        let origin = ((pixelSize - codePixels) / 2).rounded(.down)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: pixelSize, height: pixelSize), format: format).image { renderer in
            UIColor.white.setFill()
            renderer.fill(CGRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
            renderer.cgContext.interpolationQuality = .none
            UIImage(cgImage: code).draw(in: CGRect(x: origin, y: origin, width: codePixels, height: codePixels))
        }
    }

    private static func drawGradient(in context: CGContext, size: CGSize, top: UIColor, bottom: UIColor) {
        let colors = [top.cgColor, bottom.cgColor] as CFArray
        let space = CGColorSpaceCreateDeviceRGB()
        guard let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) else { return }
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
    }

    private static func drawDownloadQR(in context: CGContext, promo: Bool) {
        guard let qr = qrImage(message: LifetimePosterPolicy.posterQRURL(promo: promo), pixelSize: 270) else { return }
        context.saveGState()
        context.interpolationQuality = .none
        qr.draw(in: CGRect(x: 117, y: promo ? 1417 : 1429, width: 270, height: 270))
        context.restoreGState()
    }

    private static func drawHeadline(in context: CGContext, frame: UIImage, headline: String) {
        if headline == "打球、打牌，都能记分" { return }
        if let cgFrame = frame.cgImage,
           let strip = cgFrame.cropping(to: CGRect(x: 300, y: 1124, width: 640, height: 6)) {
            context.saveGState()
            context.interpolationQuality = .low
            UIImage(cgImage: strip).draw(in: CGRect(x: 300, y: 1130, width: 640, height: 64))
            context.restoreGState()
        }
        let baseFont = UIFont.systemFont(ofSize: 56, weight: .bold)
        let measured = (headline as NSString).size(withAttributes: [.font: baseFont])
        let font = measured.width > 620 ? UIFont.systemFont(ofSize: max(24, 56 * 620 / measured.width), weight: .bold) : baseFont
        drawCentered(headline, center: CGPoint(x: 620, y: 1161), font: font, color: UIColor(hex: 0x202127))
    }

    private static func drawBoard(in context: CGContext, scores: [String]) {
        guard scores.count >= 2 else { return }
        context.saveGState()
        context.translateBy(x: 620, y: 726)
        context.rotate(by: -5 * .pi / 180)
        let shadow = UIColor(red: 0x32 / 255, green: 0x20 / 255, blue: 0x34 / 255, alpha: 0x5C / 255)
        context.setShadow(offset: CGSize(width: 0, height: 32), blur: 52, color: shadow.cgColor)
        tile(in: context, rect: CGRect(x: -405, y: -212, width: 810, height: 440), radius: 56, color: UIColor(hex: 0x141722))
        context.setShadow(offset: .zero, blur: 0, color: nil)
        tile(in: context, rect: CGRect(x: -405, y: -220, width: 810, height: 440), radius: 56, color: UIColor(hex: 0x232631))
        for index in 0..<2 {
            let x: CGFloat = index == 0 ? -383 : 6
            tile(in: context, rect: CGRect(x: x, y: -198, width: 377, height: 396), radius: 34,
                 color: index == 0 ? UIColor(hex: 0xEB403B) : UIColor(hex: 0x1176EA))
            drawCentered(scores[index], center: CGPoint(x: x + 188.5, y: 4),
                         font: .systemFont(ofSize: 240, weight: .bold), color: .white)
            UIColor(red: 21 / 255, green: 22 / 255, blue: 36 / 255, alpha: 0.26).setFill()
            context.fill(CGRect(x: x, y: -2, width: 377, height: 4))
            UIColor.white.withAlphaComponent(0.2).setFill()
            context.fill(CGRect(x: x, y: 2, width: 377, height: 4))
        }
        context.restoreGState()
    }

    private static func tile(in context: CGContext, rect: CGRect, radius: CGFloat, color: UIColor) {
        let path = UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath
        context.addPath(path)
        context.setFillColor(color.cgColor)
        context.fillPath()
    }

    private static func drawCentered(_ text: String, center: CGPoint, font: UIFont, color: UIColor) {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(
            at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2),
            withAttributes: attributes
        )
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}
