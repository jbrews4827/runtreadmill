import Foundation
import Observation
import SwiftUI

#if canImport(UIKit)
import UIKit
typealias PlatformImage = UIImage
#elseif canImport(AppKit)
import AppKit
typealias PlatformImage = NSImage
#endif

enum DistancePhotoGuide {
    static let cardAspectRatio: CGFloat = 85.6 / 53.98
    static let heightFraction: CGFloat = 1.0 / 3.0
    static let horizontalInset: CGFloat = 18

    static func cardRect(in bounds: CGRect) -> CGRect {
        let maxWidth = max(1, bounds.width - horizontalInset * 2)
        let targetHeight = max(1, bounds.height * heightFraction)
        var width = min(maxWidth, targetHeight * cardAspectRatio)
        var height = width / cardAspectRatio
        if height > targetHeight {
            height = targetHeight
            width = height * cardAspectRatio
        }

        return CGRect(
            x: bounds.midX - width / 2,
            y: bounds.midY - height / 2,
            width: width,
            height: height
        )
    }

    static func cornerRadius(for cardWidth: CGFloat) -> CGFloat {
        max(8, cardWidth * 0.037)
    }
}

enum DistancePhotoSlot: Int, CaseIterable, Identifiable {
    case first = 1
    case second = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .first: return "1회 거리"
        case .second: return "2회 거리"
        }
    }

    var subtitle: String {
        switch self {
        case .first: return "첫 40분 후"
        case .second: return "두 번째 40분 후"
        }
    }

    fileprivate var fileName: String {
        "distance-\(rawValue).jpg"
    }
}

@Observable
final class DistancePhotoStore {
    private static let maxPixelSize: CGFloat = 480
    private static let jpegQuality: CGFloat = 0.2

    var firstImage: PlatformImage?
    var secondImage: PlatformImage?
    var captureErrorMessage: String?

    private let folderURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        folderURL = base.appendingPathComponent("RunDistancePhotos", isDirectory: true)
        try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        loadSavedPhotos()
    }

    func image(for slot: DistancePhotoSlot) -> PlatformImage? {
        switch slot {
        case .first: return firstImage
        case .second: return secondImage
        }
    }

    func save(_ image: PlatformImage, for slot: DistancePhotoSlot) {
        guard let data = compressedJPEGData(from: image) else {
            captureErrorMessage = "사진을 저장하지 못했습니다."
            return
        }

        let url = fileURL(for: slot)
        do {
            try data.write(to: url, options: .atomic)
            let stored = PlatformImage(data: data)
            switch slot {
            case .first: firstImage = stored
            case .second: secondImage = stored
            }
            captureErrorMessage = nil
        } catch {
            captureErrorMessage = "사진을 로컬에 저장하지 못했습니다."
        }
    }

    func clearAll() {
        for slot in DistancePhotoSlot.allCases {
            try? FileManager.default.removeItem(at: fileURL(for: slot))
        }
        firstImage = nil
        secondImage = nil
        captureErrorMessage = nil
    }

    private func loadSavedPhotos() {
        firstImage = loadImage(for: .first)
        secondImage = loadImage(for: .second)
    }

    private func loadImage(for slot: DistancePhotoSlot) -> PlatformImage? {
        let url = fileURL(for: slot)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return PlatformImage(data: data)
    }

    private func fileURL(for slot: DistancePhotoSlot) -> URL {
        folderURL.appendingPathComponent(slot.fileName)
    }

    private func compressedJPEGData(from image: PlatformImage) -> Data? {
        guard let cropped = centerCroppedImage(from: image),
              let resized = resizedImage(from: cropped) else { return nil }
        #if canImport(UIKit)
        return resized.jpegData(compressionQuality: Self.jpegQuality)
        #elseif canImport(AppKit)
        guard let tiff = resized.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: Self.jpegQuality])
        #else
        return nil
        #endif
    }

    private func centerCroppedImage(from image: PlatformImage) -> PlatformImage? {
        #if canImport(UIKit)
        let normalized = normalizedImage(image)
        guard let cgImage = normalized.cgImage else { return nil }
        let pixelWidth = CGFloat(cgImage.width)
        let pixelHeight = CGFloat(cgImage.height)
        guard pixelWidth > 1, pixelHeight > 1 else { return nil }

        let cropRect = DistancePhotoGuide.cardRect(
            in: CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight)
        ).integral

        guard let cropped = cgImage.cropping(to: cropRect) else { return nil }
        return UIImage(cgImage: cropped, scale: 1, orientation: .up)
        #elseif canImport(AppKit)
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let pixelWidth = CGFloat(cgImage.width)
        let pixelHeight = CGFloat(cgImage.height)
        guard pixelWidth > 1, pixelHeight > 1 else { return nil }

        let cropRect = DistancePhotoGuide.cardRect(
            in: CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight)
        ).integral

        guard let cropped = cgImage.cropping(to: cropRect) else { return nil }
        return NSImage(cgImage: cropped, size: NSSize(width: cropped.width, height: cropped.height))
        #else
        return nil
        #endif
    }

    #if canImport(UIKit)
    private func normalizedImage(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = image.scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }
    #endif

    private func resizedImage(from image: PlatformImage) -> PlatformImage? {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > 0 else { return nil }

        let scale = min(1, Self.maxPixelSize / longest)
        let target = CGSize(width: max(1, floor(size.width * scale)), height: max(1, floor(size.height * scale)))

        #if canImport(UIKit)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        #elseif canImport(AppKit)
        let resized = NSImage(size: target)
        resized.lockFocus()
        image.draw(
            in: CGRect(origin: .zero, size: target),
            from: CGRect(origin: .zero, size: size),
            operation: .copy,
            fraction: 1
        )
        resized.unlockFocus()
        return resized
        #else
        return nil
        #endif
    }
}

extension Image {
    init(platformImage: PlatformImage) {
        #if canImport(UIKit)
        self.init(uiImage: platformImage)
        #elseif canImport(AppKit)
        self.init(nsImage: platformImage)
        #endif
    }
}
