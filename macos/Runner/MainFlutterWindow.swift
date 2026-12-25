import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.setContentSize(NSSize(width: 1400, height: 900))
    self.contentMinSize = NSSize(width: 1100, height: 720)
    self.title = "Disk Cleaner"
    // The dark ground of the app reaches behind the window buttons.
    self.styleMask.insert(.fullSizeContentView)
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    self.appearance = NSAppearance(named: .darkAqua)
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)

    PlatformChannel.register(with: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}
