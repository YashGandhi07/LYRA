import Foundation
import ImageIO
import LYRAKit
import Vision

/// Classifies a meal photo with Apple's built-in on-device model. The image is held in memory only for this call;
/// it is never written to disk or sent anywhere.
enum MealPhoto {
    static func suggestions(from data: Data) async -> PhotoFoodSuggestions {
        await Task.detached(priority: .userInitiated) {
            // Downscale while decoding: the classifier needs far fewer pixels than a camera photo has.
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceThumbnailMaxPixelSize: 1024,
                                         kCGImageSourceCreateThumbnailWithTransform: true]
            guard let src = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
                return .none
            }
            let request = VNClassifyImageRequest()
            do { try VNImageRequestHandler(cgImage: image).perform([request]) }
            catch { return .none }
            let obs = (request.results ?? []).map { (identifier: $0.identifier, confidence: $0.confidence) }
            return PhotoFood.suggestions(obs)
        }.value
    }
}
