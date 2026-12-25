import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  /// The height of the row with the app's name, see Shell in lib/app/app.dart.
  static let headerHeight: CGFloat = 40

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
    self.collectionBehavior.insert(.fullScreenPrimary)
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)

    PlatformChannel.register(with: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }

  /// The Flutter view lies under the title bar and takes its clicks, so the window does here
  /// what a title bar does: a drag moves it, a double click fills the screen.
  override func sendEvent(_ event: NSEvent) {
    guard event.type == .leftMouseDown, isInHeader(event.locationInWindow) else {
      return super.sendEvent(event)
    }
    if event.clickCount == 2 {
      doubleClickHeader()
    } else {
      performDrag(with: event)
    }
  }

  private func isInHeader(_ point: NSPoint) -> Bool {
    if styleMask.contains(.fullScreen) || point.y < frame.height - Self.headerHeight { return false }
    // Not the edge, which resizes, nor the window's own buttons.
    if point.y > frame.height - 4 || point.x < 4 || point.x > frame.width - 4 { return false }
    let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
    return !buttons.compactMap { standardWindowButton($0) }.contains {
      $0.convert($0.bounds, to: nil).insetBy(dx: -4, dy: -4).contains(point)
    }
  }

  /// What System Settings says a double click on a title bar does.
  private func doubleClickHeader() {
    switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
    case "Minimize": performMiniaturize(nil)
    case "None": break
    default: performZoom(nil)
    }
  }
}
