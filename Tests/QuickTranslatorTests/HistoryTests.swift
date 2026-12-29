import AppKit
import Carbon.HIToolbox
import XCTest

@testable import QuickTranslator

final class HistoryTests: XCTestCase {
  @MainActor
  func testHistorySurvivesReopeningAndRestoreIsLocal() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "history.sqlite")
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    do {
      let model = Translator(history: History(url: url), clipboard: board) { _, _, _ in
        "Ich habe eine Frage."
      }
      model.text = "Ich habe ein Frage."
      model.mode = .fixGerman
      model.prettify = true
      model.submit()
      for _ in 0..<100 where model.busy { try await Task.sleep(for: .milliseconds(5)) }
      XCTAssertNil(model.history.error)
      model.saveDraft()
    }
    let history = History(url: url)
    let model = Translator(history: history, clipboard: board) { _, _, _ in
      XCTFail("Restore submitted text")
      return ""
    }
    history.toggle()
    XCTAssertEqual(history.entries.count, 1)
    history.query = "EINE"
    let entry = try XCTUnwrap(history.selected)
    XCTAssertEqual(entry.answer, "Ich habe eine Frage.")
    history.query = "ein Frage"
    XCTAssertEqual(history.entries.count, 1)
    model.text = "unfinished"
    board.clearContents()
    board.setString("existing", forType: .string)
    model.restore(entry)
    XCTAssertEqual(model.text, "Ich habe ein Frage.")
    XCTAssertEqual(model.result, "Ich habe eine Frage.")
    XCTAssertEqual(model.mode, .fixGerman)
    XCTAssertTrue(model.prettify)
    XCTAssertFalse(history.isOpen)
    XCTAssertEqual(board.string(forType: .string), "existing")
    model.saveDraft()
    history.toggle()
    XCTAssertEqual(history.entries.count, 2)
    XCTAssertEqual(history.selected?.original, "unfinished")
    XCTAssertNil(history.selected?.answer)
    history.move(1)
    XCTAssertEqual(history.selected, entry)
    model.copyHistory(entry, original: true)
    XCTAssertEqual(board.string(forType: .string), entry.original)
    model.copyHistory(entry, original: false)
    XCTAssertEqual(board.string(forType: .string), entry.answer)
    history.remove(entry)
    XCTAssertEqual(history.entries.count, 1)
    history.clear()
    let fresh = History(url: url)
    fresh.toggle()
    XCTAssertTrue(fresh.entries.isEmpty)
    XCTAssertNil(fresh.error)
  }

  @MainActor
  func testDeletedSubmissionStaysDeleted() async throws {
    let history = History()
    history.toggle()
    let entry = try XCTUnwrap(history.record("Hallo", mode: .germanToEnglish, prettify: false))
    history.remove(entry)
    history.complete(entry, with: "Hello")
    history.close()
    history.toggle()
    XCTAssertTrue(history.entries.isEmpty)
    XCTAssertNil(history.error)
  }

  @MainActor
  func testClosingKeepsRowsUntilDrawerIsHidden() async {
    let history = History()
    history.record("one", mode: .englishToGerman, prettify: false)
    history.record("two", mode: .englishToGerman, prettify: false)
    history.toggle()
    history.query = "one"
    history.close()
    XCTAssertEqual(history.entries.map(\.original), ["one"])
    history.toggle()
    history.finishClosing()
    XCTAssertEqual(history.entries.count, 2)
    history.close()
    history.finishClosing()
    XCTAssertTrue(history.entries.isEmpty)
    XCTAssertNil(history.selected)
  }

  @MainActor
  func testPanelShortcuts() async throws {
    _ = NSApplication.shared
    let history = History()
    let panel = TranslatorPanel(history: history)
    history.record("one", mode: .englishToGerman, prettify: false)
    history.record("two", mode: .englishToGerman, prettify: true)
    func key(_ code: Int, _ flags: NSEvent.ModifierFlags = [], repeating: Bool = false) -> NSEvent {
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
        windowNumber: panel.windowNumber, context: nil, characters: "",
        charactersIgnoringModifiers: "",
        isARepeat: repeating, keyCode: UInt16(code))!
    }
    XCTAssertTrue(panel.performKeyEquivalent(with: key(kVK_ANSI_H, .command)))
    panel.sendEvent(key(kVK_ANSI_H, .command, repeating: true))
    XCTAssertTrue(history.isOpen)
    panel.sendEvent(key(kVK_DownArrow))
    XCTAssertEqual(history.selected?.original, "one")
    panel.sendEvent(key(kVK_UpArrow))
    XCTAssertEqual(history.selected?.original, "two")
    panel.sendEvent(key(kVK_ANSI_F, .command))
    XCTAssertTrue(history.searching)
    panel.sendEvent(key(kVK_Escape))
    XCTAssertFalse(history.isOpen)
    panel.sendEvent(key(kVK_ANSI_H, .command))
    panel.sendEvent(key(kVK_Return))
    XCTAssertFalse(history.isOpen)
  }
}
