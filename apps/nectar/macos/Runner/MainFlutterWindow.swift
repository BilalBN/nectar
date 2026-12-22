import Cocoa
import FlutterMacOS
import ImageIO
import Vision

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    // Open at a comfortable size, centred, and never smaller than the
    // layout needs.
    let size = NSSize(width: 1280, height: 820)
    self.setContentSize(size)
    self.minSize = NSSize(width: 980, height: 640)
    self.title = "Nectar"
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)

    // Photos Nectar's own picture library can't read (HEIC): macOS turns
    // them into JPEG for the claims report.
    let photo = FlutterMethodChannel(
      name: "nectar/photo",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    photo.setMethodCallHandler { call, result in
      // The words on a bill photo, read on this Mac (nothing leaves it).
      if call.method == "readText" {
        guard let args = call.arguments as? [String: Any],
          let typed = args["bytes"] as? FlutterStandardTypedData
        else {
          result(nil)
          return
        }
        DispatchQueue.global(qos: .userInitiated).async {
          let boxes = BillText.read(typed.data)
          DispatchQueue.main.async { result(boxes) }
        }
        return
      }
      guard call.method == "toJpeg",
        let args = call.arguments as? [String: Any],
        let typed = args["bytes"] as? FlutterStandardTypedData
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      let maxSide = (args["maxSide"] as? NSNumber)?.intValue ?? 0
      let quality = (args["quality"] as? NSNumber)?.doubleValue ?? 0.8
      DispatchQueue.global(qos: .userInitiated).async {
        let out = PhotoToJpeg.convert(typed.data, maxSide: maxSide, quality: quality)
        DispatchQueue.main.async {
          result(out.map { FlutterStandardTypedData(bytes: $0) })
        }
      }
    }

    super.awakeFromNib()
  }
}

/// Any photo macOS can open (HEIC, JPEG, PNG...), turned the right way up,
/// as JPEG. maxSide 0 keeps the full size.
enum PhotoToJpeg {
  static func convert(_ data: Data, maxSide: Int, quality: Double) -> Data? {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    var side = maxSide
    if side <= 0 {
      let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
      let w = (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
      let h = (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
      side = max(w, h)
    }
    if side <= 0 { side = 4096 }
    let opts: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: side,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    else { return nil }
    let out = NSMutableData()
    guard
      let dest = CGImageDestinationCreateWithData(
        out as CFMutableData, "public.jpeg" as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(
      dest, image,
      [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return out as Data
  }
}

/// Text on a photo, read with the Mac's own text recognition. Each piece is
/// [text, left, top, right, bottom], 0 to 1 from the top left.
enum BillText {
  static func read(_ data: Data) -> [[Any]]? {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let opts: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: 3000,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    else { return nil }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    request.recognitionLanguages = ["en-IN", "en-US"]
    let handler = VNImageRequestHandler(cgImage: image, options: [:])
    do {
      try handler.perform([request])
    } catch {
      return nil
    }
    var out: [[Any]] = []
    for o in request.results ?? [] {
      guard let text = o.topCandidates(1).first?.string else { continue }
      let b = o.boundingBox  // From the bottom left.
      out.append([text, Double(b.minX), Double(1 - b.maxY), Double(b.maxX), Double(1 - b.minY)])
    }
    return out
  }
}
