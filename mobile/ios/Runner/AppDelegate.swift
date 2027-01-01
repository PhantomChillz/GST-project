import Flutter
import ImageIO
import UIKit
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let recognitionQueue = DispatchQueue(label: "dev.gstcheck.ocr", qos: .userInitiated)

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ReceiptOCR") else { return }

    let channel = FlutterMethodChannel(name: "dev.gstcheck/ocr", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [recognitionQueue] call, result in
      guard call.method == "photo" || call.method == "frame" else {
        result(FlutterMethodNotImplemented)
        return
      }

      let arguments = call.arguments as? [String: Any] ?? [:]
      let isPhoto = call.method == "photo"
      recognitionQueue.async {
        do {
          let handler = try Self.imageHandler(arguments, isPhoto: isPhoto)
          let request = VNRecognizeTextRequest()
          request.recognitionLevel = .accurate
          request.recognitionLanguages = ["en-US"]
          request.usesLanguageCorrection = false
          try handler.perform([request])
          let lines = request.results?.compactMap { $0.topCandidates(1).first?.string } ?? []
          DispatchQueue.main.async { result(lines.joined(separator: "\n")) }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "ocr", message: "Could not read the image.", details: nil))
          }
        }
      }
    }
  }

  private enum ImageError: Error {
    case invalidImage
  }

  private static func imageHandler(_ arguments: [String: Any], isPhoto: Bool) throws -> VNImageRequestHandler {
    if isPhoto {
      guard let path = arguments["path"] as? String else { throw ImageError.invalidImage }
      let url = URL(fileURLWithPath: path)
      guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
              kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceCreateThumbnailWithTransform: true,
              kCGImageSourceThumbnailMaxPixelSize: 3200,
            ] as CFDictionary) else { throw ImageError.invalidImage }
      let orientation: CGImagePropertyOrientation
      switch arguments["rotation"] as? Int {
      case 90: orientation = .right
      case 180: orientation = .down
      case 270: orientation = .left
      default: orientation = .up
      }
      return VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:])
    }

    guard let typedData = arguments["bytes"] as? FlutterStandardTypedData,
          let width = arguments["width"] as? Int, let height = arguments["height"] as? Int,
          let rowBytes = arguments["rowBytes"] as? Int,
          width > 0, height > 0, rowBytes >= width * 4, typedData.data.count >= rowBytes * height,
          let provider = CGDataProvider(data: typedData.data as CFData),
          let image = CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: rowBytes, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue).union(.byteOrder32Little),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
          ) else { throw ImageError.invalidImage }
    return VNImageRequestHandler(cgImage: image, options: [:])
  }
}
