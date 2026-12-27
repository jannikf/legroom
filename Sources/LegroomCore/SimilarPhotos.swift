import Foundation
import Vision

/// Pictures that look nearly the same and were made close together, such as a burst.
/// Only loose files: the Photos library finds its own duplicates.
public struct SimilarPhotos: Sendable, Identifiable {
    public let files: [UserFile]
    public var id: String { files[0].path }

    public init(files: [UserFile]) { self.files = files }

    static let extensions: Set<String> = ["jpg", "jpeg", "heic", "png", "tif", "tiff", "webp"]
    /// Strict on purpose: missing a pair is better than suggesting two different pictures.
    static let maximumDistance: Float = 0.35
    static let window: TimeInterval = 10 * 60

    public static func find(in files: [UserFile]) throws -> [SimilarPhotos] {
        let pictures = files.filter { extensions.contains(($0.path as NSString).pathExtension.lowercased()) }
            .sorted { $0.modified < $1.modified }
        var groups: [[UserFile]] = [], current: [UserFile] = [], last: VNFeaturePrintObservation?
        func finish() {
            if current.count > 1 { groups.append(current) }
            current = []
        }
        for (index, file) in pictures.enumerated() {
            try Task.checkCancellation()
            // Nothing made around the same time means nothing to compare with.
            let near = [index - 1, index + 1].contains {
                pictures.indices.contains($0) && abs(pictures[$0].modified.timeIntervalSince(file.modified)) <= window
            }
            guard near, let print = autoreleasepool(invoking: { featurePrint(file.path) }) else { finish(); last = nil; continue }
            var distance = Float.infinity
            if let last, let previous = current.last, file.modified.timeIntervalSince(previous.modified) <= window {
                try? last.computeDistance(&distance, to: print)
            }
            if distance > maximumDistance { finish() }
            current.append(file)
            last = print
        }
        finish()
        return groups.map { SimilarPhotos(files: $0.sorted { $0.bytes > $1.bytes }) }
            .sorted { $0.files.reduce(0) { $0 + $1.bytes } > $1.files.reduce(0) { $0 + $1.bytes } }
    }

    private static func featurePrint(_ path: String) -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        try? VNImageRequestHandler(url: URL(fileURLWithPath: path)).perform([request])
        return request.results?.first
    }
}
