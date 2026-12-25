import Cocoa
import FlutterMacOS

// The app starts itself a second time to scan (lib/bridge/scan_process.dart). That process has
// no window and no Dock icon, only a Flutter engine that runs `scanMain`.
if CommandLine.arguments.contains("--scan-worker") {
  let app = NSApplication.shared
  app.setActivationPolicy(.prohibited)
  let engine = FlutterEngine(name: "scan", project: nil, allowHeadlessExecution: true)
  guard engine.run(withEntrypoint: "scanMain") else { exit(70) }
  withExtendedLifetime(engine) { app.run() }
} else {
  _ = NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv)
}
