import Cocoa
import FlutterMacOS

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

    super.awakeFromNib()
  }
}
