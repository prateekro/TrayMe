import Foundation
import os
import Vision

/// Reads text in images with Apple's Vision framework, on this Mac.
/// An actor, so only one image is processed at a time.
actor TextRecognizer {
    static let shared = TextRecognizer()
    private static let maxLength = 20_000

    /// Returns an empty string when the image has no text, and nil when it can't be read.
    func text(in url: URL) -> String? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return autoreleasepool {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            do {
                try VNImageRequestHandler(url: url).perform([request])
            } catch {
                Log.clipboard.error("Text recognition failed: \(error.localizedDescription)")
                return nil
            }
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return String(lines.joined(separator: "\n").prefix(Self.maxLength))
        }
    }
}
