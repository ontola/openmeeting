import Cocoa
import FlutterMacOS
import ObjectiveC

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    hideTextFieldFocusRing()
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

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
