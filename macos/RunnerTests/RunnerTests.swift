import Cocoa
import XCTest

class RunnerTests: XCTestCase {
  private func click(_ window: NSWindow, _ x: CGFloat, fromTop: CGFloat, count: Int) {
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      let event = NSEvent.mouseEvent(
        with: type, location: NSPoint(x: x, y: window.frame.height - fromTop),
        modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count,
        pressure: 1)!
      window.sendEvent(event)
    }
    RunLoop.main.run(until: Date().addingTimeInterval(0.6))
  }

  func testDoubleClickOnTheHeaderFillsTheScreenAndBack() throws {
    let window = try XCTUnwrap(NSApp.windows.first { $0.title == "Disk Cleaner" })
    let screen = try XCTUnwrap(window.screen).visibleFrame
    let before = window.frame
    XCTAssertLessThan(before.width, screen.width)

    click(window, 700, fromTop: 200, count: 2)
    XCTAssertEqual(window.frame, before, "a double click elsewhere is not for the window")

    click(window, 700, fromTop: 34, count: 2)
    XCTAssertEqual(window.frame.width, screen.width, accuracy: 20)
    XCTAssertEqual(window.frame.height, screen.height, accuracy: 20)

    click(window, 700, fromTop: 14, count: 2)
    XCTAssertEqual(window.frame.width, before.width, accuracy: 2)
  }
}
