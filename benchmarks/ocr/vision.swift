import Foundation
import Vision
import ImageIO

struct Sample: Decodable { let id: String; let image: String }
struct Result: Encodable { let id: String; let text: String; let milliseconds: Double }
let directory = URL(fileURLWithPath: CommandLine.arguments[1])
let samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: directory.appendingPathComponent("manifest.json")))
let level = CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "fast" ? VNRequestTextRecognitionLevel.fast : .accurate
let encoder = JSONEncoder()
for sample in samples {
    let start = Date()
    let url = directory.appendingPathComponent(sample.image)
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 3200
          ] as CFDictionary) else { throw CocoaError(.fileReadCorruptFile) }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = level
    request.recognitionLanguages = ["en-US"]
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: image, orientation: .up, options: [:]).perform([request])
    let text = request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n") ?? ""
    print(String(decoding: try encoder.encode(Result(id: sample.id, text: text, milliseconds: Date().timeIntervalSince(start) * 1000)), as: UTF8.self))
}
