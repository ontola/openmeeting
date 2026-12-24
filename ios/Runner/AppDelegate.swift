import Flutter
import UIKit
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    registerTextRecognition(engineBridge.applicationRegistrar.messenger())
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
