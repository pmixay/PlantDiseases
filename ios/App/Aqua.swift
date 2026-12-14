import CryptoKit
import Foundation
import TensorFlowLiteC
import UIKit

// The exact 2.7.5 graph fixes label order, normalization and input dimensions.
// Do not apply this profile to a new model without validating its sidecar.
enum Aqua {
  static let digest = "317f0cd99ef6b6f19f326e6bb27582002a35623b8d367e52ebf8021aa45c7373"
  static let path = URL.applicationSupportDirectory.appendingPathComponent("aqua-2.7.5.tflite")
  static var installed: Bool { FileManager.default.fileExists(atPath: path.path) }
  struct Manifest: Decodable {
    let available: Bool
    let sha256: String?
    let bundle_sha256: String?
  }
  static func check(_ data: Data) throws {
    guard data.count == 6_125_172,
      SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == digest
    else { throw APIError.invalid }
  }
  static func install() async throws {
    let manifest: Manifest = try await API.fetch(API.request("aqua/manifest"))
    guard manifest.available, manifest.sha256 == digest,
      manifest.bundle_sha256 == "9eb1186e159d0f2f0cb81cd53bcaad3781522590d36387297259cb457e764ce4"
    else { throw APIError.unavailable }
    let (data, response) = try await URLSession.shared.data(for: API.request("aqua/model"))
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw APIError.unavailable }
    try check(data)
    try data.write(to: path, options: [.atomic, .completeFileProtection])
  }

  static func pixels(_ image: CGImage, width: Int, height: Int, rect: CGRect) throws -> [UInt8] {
    var buffer = [UInt8](repeating: 0, count: width * height * 4)
    try buffer.withUnsafeMutableBytes { bytes in
      guard
        let ctx = CGContext(
          data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
      else { throw APIError.invalid }
      ctx.interpolationQuality = .low
      ctx.draw(image, in: rect)
    }
    return buffer
  }

  static func blurry(_ image: CGImage) throws -> Bool {
    let scale = min(1, 320.0 / Double(max(image.width, image.height)))
    let w = Int(Double(image.width) * scale)
    let h = Int(Double(image.height) * scale)
    guard w > 2, h > 2 else { return true }
    let data = try pixels(image, width: w, height: h, rect: CGRect(x: 0, y: 0, width: w, height: h))
    var gray = [Int](repeating: 0, count: w * h)
    for i in gray.indices {
      let r = Int(data[4 * i])
      let g = Int(data[4 * i + 1])
      let b = Int(data[4 * i + 2])
      gray[i] = (r * 19595 + g * 38470 + b * 7471 + 32768) >> 16
    }
    var sum = 0.0
    var squares = 0.0
    for y in 1..<(h - 1) {
      for x in 1..<(w - 1) {
        let i = y * w + x
        let value = Double(gray[i - w] + gray[i + w] + gray[i - 1] + gray[i + 1] - 4 * gray[i])
        sum += value
        squares += value * value
      }
    }
    let count = Double((w - 2) * (h - 2))
    return squares / count - (sum / count) * (sum / count) < 50
  }

  static func predict(_ data: Data) async throws -> Diagnosis {
    guard installed else { throw APIError.unavailable }
    guard let image = UIImage(data: data)?.cgImage else { throw APIError.invalid }
    if try blurry(image) {
      return Diagnosis(
        class_name: "unknown", confidence: 0, warnings: ["offline_aqua", "blurry_image"],
        family: "aqua")
    }
    let scale = 235.0 / Double(min(image.width, image.height))
    let w = Int((Double(image.width) * scale).rounded())
    let h = Int((Double(image.height) * scale).rounded())
    let rgb = try pixels(
      image, width: 224, height: 224,
      rect: CGRect(x: -(w - 224) / 2, y: -(h - 224) / 2, width: w, height: h))
    let mean: [Float] = [0.485, 0.456, 0.406]
    let std: [Float] = [0.229, 0.224, 0.225]
    var input = [Float](repeating: 0, count: 224 * 224 * 3)
    for i in input.indices {
      input[i] = (Float(rgb[(i / 3) * 4 + i % 3]) / 255 - mean[i % 3]) / std[i % 3]
    }
    let modelBytes = try Data(contentsOf: path)
    try check(modelBytes)
    var logits = [Float](repeating: 0, count: Diagnosis.labels.count)
    try modelBytes.withUnsafeBytes { bytes in
      guard let model = TfLiteModelCreate(bytes.baseAddress, bytes.count) else {
        throw APIError.invalid
      }
      defer { TfLiteModelDelete(model) }
      guard let runner = TfLiteInterpreterCreate(model, nil) else { throw APIError.invalid }
      defer { TfLiteInterpreterDelete(runner) }
      guard TfLiteInterpreterAllocateTensors(runner) == kTfLiteOk,
        let tensor = TfLiteInterpreterGetInputTensor(runner, 0),
        input.withUnsafeBytes({ TfLiteTensorCopyFromBuffer(tensor, $0.baseAddress, $0.count) })
          == kTfLiteOk,
        TfLiteInterpreterInvoke(runner) == kTfLiteOk,
        let output = TfLiteInterpreterGetOutputTensor(runner, 0),
        logits.withUnsafeMutableBytes({ TfLiteTensorCopyToBuffer(output, $0.baseAddress, $0.count) }
        ) == kTfLiteOk
      else { throw APIError.invalid }
    }
    guard let best = logits.max(), logits.allSatisfy({ $0.isFinite }) else {
      throw APIError.invalid
    }
    let weights = logits.map { exp($0 - best) }
    let sum = weights.reduce(0, +)
    let probs = Dictionary(uniqueKeysWithValues: zip(Diagnosis.labels, weights.map { $0 / sum }))
    let top = Diagnosis.labels.sorted { probs[$0]! > probs[$1]! }.prefix(3).map {
      Diagnosis.Candidate(class: $0, confidence: probs[$0]!)
    }
    let key = top[0].class
    return try Diagnosis(
      class_name: key, disease_name: names[key]?[0], disease_name_ru: names[key]?[1],
      confidence: top[0].confidence, all_probs: probs, top_k: top, warnings: ["offline_aqua"],
      family: "aqua", is_healthy: key == "healthy"
    ).validated()
  }
}
