import Foundation
import Vision

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

nonisolated enum DistanceOCR {
    static func recognizeDistance(in image: PlatformImage) async -> Double? {
        guard let cgImage = cgImage(from: image) else { return nil }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: recognizeDistanceSync(in: cgImage))
            }
        }
    }

    static func parseDistance(from texts: [String]) -> Double? {
        let candidates = texts.flatMap(distanceCandidates(in:))
        guard !candidates.isEmpty else { return nil }

        let plausible = candidates.filter { $0.value >= 0 && $0.value <= 99.99 }
        let pool = plausible.isEmpty ? candidates : plausible

        if let decimal = pool.first(where: { $0.hasDecimal && $0.value <= 99.99 }) {
            return decimal.value
        }

        return pool.max(by: { $0.score < $1.score })?.value
    }

    private static func recognizeDistanceSync(in cgImage: CGImage) -> Double? {
        let accurate = recognizeTexts(in: cgImage, level: .accurate)
        if let distance = parseDistance(from: accurate) {
            return distance
        }

        let fast = recognizeTexts(in: cgImage, level: .fast)
        return parseDistance(from: fast)
    }

    private static func recognizeTexts(
        in cgImage: CGImage,
        level: VNRequestTextRecognitionLevel
    ) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }

        let observations = request.results ?? []
        return observations.flatMap { observation in
            observation.topCandidates(3).map(\.string)
        }
    }

    private static func distanceCandidates(in text: String) -> [(value: Double, hasDecimal: Bool, score: Int)] {
        let normalized = normalize(text)
        let pattern = #"\d{1,4}(?:\.\d{1,3})?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        let range = NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)
        return regex.matches(in: normalized, range: range).compactMap { match in
            guard let matchRange = Range(match.range, in: normalized) else { return nil }
            return interpretedDistance(from: String(normalized[matchRange]))
        }
    }

    private static func interpretedDistance(from raw: String) -> (value: Double, hasDecimal: Bool, score: Int)? {
        if raw.contains(".") {
            guard let value = Double(raw) else { return nil }
            return (value, true, 3)
        }

        guard let integer = Int(raw) else { return nil }

        // Treadmill distances usually keep two decimal places, so 325 is treated as 3.25.
        if raw.count >= 3 {
            let value = Double(integer) / 100
            return (value, true, 2)
        }

        return (Double(integer), false, 1)
    }

    private static func normalize(_ text: String) -> String {
        let mapped = text.map { character -> Character in
            switch character {
            case "O", "o", "D", "Q": return "0"
            case "I", "l", "|", "!": return "1"
            case "Z", "z": return "2"
            case "S", "s": return "5"
            case "B": return "8"
            case ",", "·", "•": return "."
            default: return character
            }
        }

        return String(mapped)
            .replacingOccurrences(of: "km", with: " ", options: .caseInsensitive)
            .replacingOccurrences(of: " ", with: "")
    }

    private static func cgImage(from image: PlatformImage) -> CGImage? {
        #if canImport(UIKit)
        if let cgImage = image.cgImage {
            return cgImage
        }

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        return rendered.cgImage
        #elseif canImport(AppKit)
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #else
        return nil
        #endif
    }
}
