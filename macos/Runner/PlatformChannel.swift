import Cocoa
import FlutterMacOS

/// What Dart cannot do itself. Every method is small; errors come back as FlutterError.
enum PlatformChannel {
  private static let queue = DispatchQueue(label: "disk_cleaner.platform", qos: .userInitiated)

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "disk_cleaner/platform", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      func text(_ key: String) -> String { args[key] as? String ?? "" }
      // File work can take long: never on the main thread.
      func inBackground(_ work: @escaping () throws -> Any?) {
        queue.async {
          let answer: Any?
          do {
            answer = try work()
          } catch {
            answer = FlutterError(
              code: call.method, message: error.localizedDescription, details: nil)
          }
          DispatchQueue.main.async { result(answer) }
        }
      }

      switch call.method {
      case "trash":
        let path = text("path")
        inBackground { try trash(path) }
      case "restore":
        let (from, to) = (text("trashed"), text("original"))
        inBackground { try restore(from, to) }
      case "volumeFacts":
        let path = text("path")
        inBackground { try volumeFacts(path) }
      case "fullDiskAccess":
        inBackground { hasFullDiskAccess() }
      case "runningApps":
        result(
          NSWorkspace.shared.runningApplications.map {
            ["id": $0.bundleIdentifier, "name": $0.localizedName]
          })
      case "openFullDiskAccessSettings":
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
        NSWorkspace.shared.open(URL(string: pane)!)
        result(nil)
      case "reveal":
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: text("path"))])
        result(nil)
      case "chooseFolder":
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.showsHiddenFiles = true
        panel.prompt = "Never touch"
        panel.begin { answer in result(answer == .OK ? panel.url?.path : nil) }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func trash(_ path: String) throws -> String {
    var moved: NSURL?
    try FileManager.default.trashItem(
      at: URL(fileURLWithPath: path), resultingItemURL: &moved)
    guard let place = moved?.path else {
      throw CocoaError(.fileWriteUnknown)
    }
    return place
  }

  private static func restore(_ from: String, _ to: String) throws -> Any? {
    let target = URL(fileURLWithPath: to)
    try FileManager.default.createDirectory(
      at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    // moveItem refuses when something is already there.
    try FileManager.default.moveItem(at: URL(fileURLWithPath: from), to: target)
    return nil
  }

  private static func volumeFacts(_ path: String) throws -> [String: Int] {
    let values = try URL(fileURLWithPath: path).resourceValues(forKeys: [
      .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
      .volumeAvailableCapacityForImportantUsageKey,
    ])
    let free = values.volumeAvailableCapacity ?? 0
    let withPurgeable = Int(values.volumeAvailableCapacityForImportantUsage ?? 0)
    return [
      "total": values.volumeTotalCapacity ?? 0,
      "free": free,
      "purgeable": max(0, withPurgeable - free),
    ]
  }

  /// This file can be opened only by an app that has the permission.
  private static func hasFullDiskAccess() -> Bool {
    let fd = open("/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
    if fd < 0 { return false }
    close(fd)
    return true
  }
}
