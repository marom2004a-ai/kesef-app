import Foundation
import UIKit
import Vision

/// זיהוי טקסט מצילום קבלה — באייפון עצמו (Apple Vision), בלי שרת ובלי לשלוח את התמונה לשום מקום.
enum ReceiptOCR {
    /// מחזיר את שורות הטקסט מלמעלה למטה
    static func lines(from imageData: Data) async -> [String] {
        guard let cg = UIImage(data: imageData)?.cgImage else { return [] }
        return await Task.detached(priority: .userInitiated) { () -> [String] in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            let supported = (try? request.supportedRecognitionLanguages()) ?? []
            request.recognitionLanguages = ["he-IL", "en-US"].filter { supported.contains($0) }
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            guard (try? handler.perform([request])) != nil else { return [] }
            let obs = request.results ?? []
            // Vision: y גדל כלפי מעלה — ממיינים מלמעלה למטה
            return obs.sorted { $0.boundingBox.midY > $1.boundingBox.midY }
                .compactMap { $0.topCandidates(1).first?.string }
        }.value
    }

    static func read(_ imageData: Data) async -> ReceiptTextParser.Result {
        ReceiptTextParser.parse(lines: await lines(from: imageData))
    }
}
