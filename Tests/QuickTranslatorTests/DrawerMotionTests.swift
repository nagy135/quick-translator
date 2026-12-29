import XCTest

@testable import QuickTranslator

final class DrawerMotionTests: XCTestCase {
  func testExpandedPanelUsesMiddleSixtyPercentOfEachDisplay() {
    for screen in [
      NSRect(x: 0, y: 0, width: 1920, height: 1080),
      NSRect(x: 210, y: -982, width: 1512, height: 950),
      NSRect(x: -1280, y: 32, width: 1280, height: 723),
    ] {
      let layout = PanelLayout(screen: screen)
      for height: CGFloat in [106, 177, 250] {
        let frame = layout.frame(editorHeight: height, fraction: 1)
        XCTAssertEqual(frame.midX, screen.midX)
        XCTAssertEqual(frame.minY - screen.minY, screen.height * 0.2, accuracy: 0.5)
        XCTAssertEqual(screen.maxY - frame.maxY, screen.height * 0.2, accuracy: 0.5)
        XCTAssertEqual(frame.height, screen.height * 0.6, accuracy: 1)
      }
    }
  }

  func testBothEdgesMoveTogetherAndReturnToRest() {
    let layout = PanelLayout(screen: NSRect(x: 0, y: 0, width: 1600, height: 1000))
    var motion = DrawerMotion()
    func frame() -> NSRect { layout.frame(editorHeight: 106, fraction: motion.fraction) }
    let closed = frame()
    XCTAssertEqual(closed.maxY, 680)
    XCTAssertEqual(closed.height, 106)
    XCTAssertFalse(motion.advance(open: true, elapsed: 0.08, reduceMotion: false))
    let partial = frame()
    XCTAssertLessThan(partial.minY, closed.minY)
    XCTAssertGreaterThan(partial.maxY, closed.maxY)
    XCTAssertFalse(motion.advance(open: true, elapsed: 0.04, reduceMotion: false))
    XCTAssertLessThan(frame().minY, partial.minY)
    XCTAssertGreaterThan(frame().maxY, partial.maxY)
    XCTAssertFalse(motion.advance(open: false, elapsed: 0.04, reduceMotion: false))
    XCTAssertEqual(frame(), partial)
    XCTAssertTrue(motion.advance(open: false, elapsed: 1, reduceMotion: false))
    XCTAssertEqual(frame(), closed)
  }

  func testRapidReversalsRetraceTheSameFrames() {
    var motion = DrawerMotion()
    XCTAssertFalse(motion.advance(open: true, elapsed: 0.1, reduceMotion: false))
    let mid = motion.fraction
    XCTAssertGreaterThan(mid, 0)
    XCTAssertLessThan(mid, 1)

    for _ in 0..<20 {
      XCTAssertFalse(motion.advance(open: false, elapsed: 0.025, reduceMotion: false))
      XCTAssertLessThan(motion.fraction, mid)
      XCTAssertGreaterThan(motion.fraction, 0)
      XCTAssertFalse(motion.advance(open: true, elapsed: 0.025, reduceMotion: false))
      XCTAssertEqual(motion.fraction, mid, accuracy: 0.0001)
    }

    XCTAssertTrue(motion.advance(open: true, elapsed: 1, reduceMotion: false))
    XCTAssertEqual(motion.fraction, 1)
    XCTAssertTrue(motion.advance(open: false, elapsed: 1, reduceMotion: false))
    XCTAssertEqual(motion.fraction, 0)
  }

  func testReduceMotionSettlesImmediately() {
    var motion = DrawerMotion()
    XCTAssertTrue(motion.advance(open: true, elapsed: 0, reduceMotion: true))
    XCTAssertEqual(motion.fraction, 1)
    XCTAssertTrue(motion.advance(open: false, elapsed: 0, reduceMotion: true))
    XCTAssertEqual(motion.fraction, 0)
  }
}
