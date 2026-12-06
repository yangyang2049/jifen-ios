import CryptoKit
import Foundation
import ImageIO
import Observation
import ScoreCore
import UIKit

/// Durable content-addressed storage for player/team avatars.
///
/// Files live at `Application Support/jifen-v3/avatars/<sha256>.jpg|png`, the
/// same digest identity used by the common-data avatar API and the private
/// record participant avatar map. A reference is published only after the
/// bytes have been written atomically and the digest re-verified.
@MainActor
@Observable
final class LocalAvatarStore {
    static let shared = LocalAvatarStore()

    static let targetSide = 256
    static let minimumSide = 32
    static let maximumSide = 1024
    static let maximumBytes = 200 * 1024
    static let localTargetBytes = 150 * 1024

    private(set) var version = 0
    private let rootURL: URL
    @ObservationIgnored private let cache = NSCache<NSString, UIImage>()

    init(rootURL: URL? = nil) {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("jifen-v3/avatars", isDirectory: true)
        self.rootURL = rootURL ?? AppTestRuntime.storageRootURL?.appendingPathComponent("avatars", isDirectory: true) ?? root
        cache.countLimit = 48
        try? FileManager.default.createDirectory(at: self.rootURL, withIntermediateDirectories: true)
    }

    var storageRootURL: URL { rootURL }

    nonisolated static func sha256Hex(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func normalizedSha256(_ raw: String?) -> String? {
        guard let normalized = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              normalized.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil else { return nil }
        return normalized
    }

    nonisolated static func imageExtension(_ bytes: Data) -> String? {
        if bytes.count >= 3, bytes[0] == 0xFF, bytes[1] == 0xD8, bytes[2] == 0xFF { return "jpg" }
        if bytes.count >= 8,
           bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47,
           bytes[4] == 0x0D, bytes[5] == 0x0A, bytes[6] == 0x1A, bytes[7] == 0x0A { return "png" }
        return nil
    }

    /// Dimensions are read from the container header, never by allocating the
    /// decoded bitmap, so an oversized "decompression bomb" is rejected early.
    nonisolated static func imageDimensions(_ bytes: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0 else { return nil }
        return (width, height)
    }

    func fileURL(for sha256: String) -> URL? {
        guard let clean = Self.normalizedSha256(sha256) else { return nil }
        for ext in ["jpg", "png"] {
            let candidate = rootURL.appendingPathComponent("\(clean).\(ext)")
            if FileManager.default.fileExists(atPath: candidate.path),
               let size = try? candidate.resourceValues(forKeys: [.fileSizeKey]).fileSize,
               size > 0, size <= Self.maximumBytes {
                return candidate
            }
        }
        return nil
    }

    func hasAsset(_ sha256: String) -> Bool { fileURL(for: sha256) != nil }

    func image(for sha256: String) -> UIImage? {
        guard let clean = Self.normalizedSha256(sha256) else { return nil }
        if let cached = cache.object(forKey: clean as NSString) { return cached }
        guard let url = fileURL(for: clean), let image = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(image, forKey: clean as NSString)
        return image
    }

    func image(for avatar: AvatarRef?) -> UIImage? {
        guard let sha = avatar?.assetSha256 else { return nil }
        return image(for: sha)
    }

    /// Crops to a square if needed, scales to 256 px and walks JPEG qualities
    /// down until the file leaves the 150 KB local budget.
    func save(_ image: UIImage) -> AvatarRef? {
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let side = CGFloat(Self.targetSide)
        let square = Self.squareImage(image)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        let scaled = renderer.image { _ in
            square.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        var candidate: Data?
        for quality in [0.88, 0.8, 0.72, 0.64, 0.52, 0.42] as [CGFloat] {
            guard let data = scaled.jpegData(compressionQuality: quality) else { continue }
            candidate = data
            if data.count <= Self.localTargetBytes { break }
        }
        guard let data = candidate, data.count <= Self.maximumBytes else { return nil }
        return writeLocalBytes(data)
    }

    /// Writes bytes validated by the server contract (JPEG/PNG, 32..1024 px,
    /// <=200 KB) and verifies the digest before publishing the reference.
    func writeRemoteBytes(_ bytes: Data, expectedSha256: String) -> AvatarRef? {
        guard let clean = Self.normalizedSha256(expectedSha256),
              bytes.count > 0, bytes.count <= Self.maximumBytes,
              Self.imageExtension(bytes) != nil,
              let dimensions = Self.imageDimensions(bytes),
              dimensions.width >= Self.minimumSide, dimensions.height >= Self.minimumSide,
              dimensions.width <= Self.maximumSide, dimensions.height <= Self.maximumSide,
              Self.sha256Hex(bytes) == clean else { return nil }
        return writeLocalBytes(bytes)
    }

    @discardableResult
    func writeLocalBytes(_ bytes: Data) -> AvatarRef? {
        guard bytes.count > 0, bytes.count <= Self.maximumBytes,
              let ext = Self.imageExtension(bytes) else { return nil }
        let sha = Self.sha256Hex(bytes)
        try? FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let target = rootURL.appendingPathComponent("\(sha).\(ext)")
        if !FileManager.default.fileExists(atPath: target.path) {
            let temp = rootURL.appendingPathComponent("\(sha).\(UUID().uuidString).tmp")
            do {
                try bytes.write(to: temp, options: .atomic)
                if FileManager.default.fileExists(atPath: target.path) {
                    try? FileManager.default.removeItem(at: temp)
                } else {
                    try FileManager.default.moveItem(at: temp, to: target)
                }
            } catch {
                try? FileManager.default.removeItem(at: temp)
                return nil
            }
        }
        guard let size = try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size == bytes.count else { return nil }
        cache.removeObject(forKey: sha as NSString)
        version &+= 1
        return AvatarRef.asset(sha)
    }

    func readBytes(for sha256: String) -> Data? {
        guard let url = fileURL(for: sha256) else { return nil }
        return try? Data(contentsOf: url)
    }

    func localAssetShas() -> Set<String> {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: rootURL.path) else { return [] }
        return Set(names.compactMap { name -> String? in
            let parts = name.split(separator: ".")
            guard parts.count == 2, ["jpg", "png"].contains(String(parts[1])) else { return nil }
            return Self.normalizedSha256(String(parts[0]))
        })
    }

    private static func squareImage(_ image: UIImage) -> UIImage {
        guard let cgImage = image.cgImage else { return image }
        let width = CGFloat(cgImage.width), height = CGFloat(cgImage.height)
        let side = min(width, height)
        let rect = CGRect(x: (width - side) / 2, y: (height - side) / 2, width: side, height: side)
        guard let cropped = cgImage.cropping(to: rect) else { return image }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }
}
