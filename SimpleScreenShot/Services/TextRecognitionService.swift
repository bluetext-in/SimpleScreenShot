import CoreGraphics
import Foundation
import Vision

enum TextRecognitionError: LocalizedError {
    case noTextFound
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .noTextFound: "No text was found in the selection."
        case .failed(let reason): "Text recognition failed: \(reason)"
        }
    }
}

/// On-device OCR using Apple's Vision framework. Nothing leaves the Mac.
enum TextRecognitionService {
    /// Recognizes text in `image` and returns it as lines separated by newlines.
    nonisolated static func recognizeText(in image: CGImage) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    continuation.resume(returning: try recognizeSynchronously(image))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    nonisolated static func recognizeSynchronously(_ image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            throw TextRecognitionError.failed(error.localizedDescription)
        }
        let lines = (request.results ?? [])
            .compactMap { $0.topCandidates(1).first?.string }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { throw TextRecognitionError.noTextFound }
        return lines.joined(separator: "\n")
    }
}
