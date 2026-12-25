import Cocoa
import FlutterMacOS
import ObjectiveC
import Vision

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    hideTextFieldFocusRing()
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    registerTextRecognition(flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

/// Flutter puts a native text field over a focused TextField (for
/// accessibility and text input), and macOS draws its own focus ring around
/// that, inside the ring the app already draws. Turn the native one off, for
/// those classes only.
private func hideTextFieldFocusRing() {
  let selector = #selector(getter: NSView.focusRingType)
  let none: @convention(block) (AnyObject) -> UInt = { _ in
    NSFocusRingType.none.rawValue
  }
  let imp = imp_implementationWithBlock(none)
  for name in ["FlutterTextField", "FlutterTextInputPlugin"] {
    guard let cls = NSClassFromString(name),
      let types = method_getTypeEncoding(
        class_getInstanceMethod(cls, selector)!)
    else { continue }
    // Adds an override on this class; if it has its own already, replace that.
    if !class_addMethod(cls, selector, imp, types),
      let own = class_getInstanceMethod(cls, selector)
    {
      method_setImplementation(own, imp)
    }
  }
}

/// Reads the text in a picture on this device, for lib/data/ocr.dart.
private func registerTextRecognition(_ messenger: FlutterBinaryMessenger) {
  FlutterMethodChannel(name: "io.ontola.openmeeting/ocr", binaryMessenger: messenger)
    .setMethodCallHandler { call, result in
      switch call.method {
      case "available":
        result(true)
      case "recognize":
        guard let picture = call.arguments as? FlutterStandardTypedData else {
          result(FlutterError(code: "ocr", message: "No picture", details: nil))
          return
        }
        DispatchQueue.global(qos: .utility).async {
          let answer: Any
          do {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            // Dutch where this version of the system knows it.
            let known = (try? request.supportedRecognitionLanguages()) ?? []
            let wanted = known.filter { $0.hasPrefix("nl") } + ["en-US"]
            request.recognitionLanguages = wanted
            try VNImageRequestHandler(data: picture.data).perform([request])
            answer = (request.results ?? [])
              .compactMap { $0.topCandidates(1).first?.string }
              .joined(separator: "\n")
          } catch {
            answer = FlutterError(
              code: "ocr", message: error.localizedDescription, details: nil)
          }
          DispatchQueue.main.async { result(answer) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
}
