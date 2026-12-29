import AppKit
import XCTest

@testable import QuickTranslator

final class TranslatorTests: XCTestCase {
  func testModesAndInstructions() {
    XCTAssertEqual(Mode.englishToGerman.next, .germanToEnglish)
    XCTAssertEqual(Mode.germanToEnglish.next, .fixGerman)
    XCTAssertEqual(Mode.fixGerman.next, .englishToGerman)
    for mode in Mode.allCases {
      for prettify in [false, true] {
        let args = Claude.arguments(mode: mode, prettify: prettify)
        XCTAssertEqual(args[args.firstIndex(of: "--model")! + 1], "sonnet")
        XCTAssertEqual(args[args.firstIndex(of: "--effort")! + 1], "low")
        XCTAssertEqual(args[args.firstIndex(of: "--tools")! + 1], "")
        XCTAssertTrue(args.contains("--no-session-persistence"))
        let prompt = mode.instruction(prettify: prettify)
        XCTAssertTrue(prompt.contains(mode.target))
        XCTAssertEqual(prompt.contains("naturally"), prettify)
        XCTAssertEqual(prompt.contains("Correct German"), mode == .fixGerman)
      }
    }
  }

  @MainActor
  func testDismissResetsDirectionAfterSavingDraft() async {
    let model = Translator()
    XCTAssertEqual(model.mode, .englishToGerman)
    model.prettify = true
    for mode in [Mode.germanToEnglish, .fixGerman] {
      model.mode = mode
      model.text = "Hallo"
      model.dismiss()
      XCTAssertEqual(model.mode, .englishToGerman)
      XCTAssertTrue(model.text.isEmpty)
      XCTAssertTrue(model.prettify)
      model.history.toggle()
      XCTAssertEqual(model.history.selected?.mode, mode)
      model.history.close()
    }
  }

  func testStoredHistoryDirectionsKeepTheirMeaning() {
    XCTAssertEqual(Mode(rawValue: 0), .germanToEnglish)
    XCTAssertEqual(Mode(rawValue: 1), .englishToGerman)
    XCTAssertEqual(Mode(rawValue: 2), .fixGerman)
  }

  func testOnlyCompleteResultsAccepted() throws {
    let json = #"{"subtype":"success","result":"Hallo!","is_error":false,"stop_reason":"end_turn"}"#
    XCTAssertEqual(try Claude.output(Data(json.utf8), status: 0), "Hallo!")
    XCTAssertThrowsError(try Claude.output(Data(json.utf8), status: 1))
    for input in [
      "", "not json", json.replacingOccurrences(of: "Hallo!", with: " "),
      json.replacingOccurrences(of: "false", with: "true"),
      json.replacingOccurrences(of: "end_turn", with: "max_tokens"),
    ] {
      XCTAssertThrowsError(try Claude.output(Data(input.utf8), status: 0))
    }
  }

  func testGermanHighlighting() {
    let corrected = "Für mich  ist das\neine Frage."
    let display = Corrections.highlight(corrected, comparedTo: "Für mich ist das ein Frage.")
    XCTAssertEqual(String(display.characters), corrected)
    XCTAssertEqual(
      display.runs.filter { $0.underlineStyle != nil }.map {
        String(display[$0.range].characters)
      }, ["eine"])
  }

  @MainActor
  func testAutoCopyAndRecopy() async throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    var calls = 0
    let model = Translator(clipboard: board) { text, mode, prettify in
      calls += 1
      XCTAssertEqual(text, "Ich habe ein Frage.")
      XCTAssertEqual(mode, .fixGerman)
      XCTAssertTrue(prettify)
      return "Ich habe eine Frage."
    }
    model.text = "Ich habe ein Frage."
    model.mode = model.mode.next.next
    model.prettify.toggle()
    model.submit()
    model.submit()
    for _ in 0..<100 where model.busy { try await Task.sleep(for: .milliseconds(5)) }
    XCTAssertEqual(board.string(forType: .string), "Ich habe eine Frage.")
    XCTAssertTrue(model.copied)
    board.clearContents()
    model.copy()
    XCTAssertEqual(board.string(forType: .string), "Ich habe eine Frage.")
    XCTAssertEqual(calls, 1)
    model.mode = model.mode.next
    XCTAssertEqual(model.result, "")
    XCTAssertEqual(model.text, "Ich habe ein Frage.")
  }

  @MainActor
  func testFailureAndLateResultLeaveClipboardAlone() async throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.setString("existing", forType: .string)
    var pending: CheckedContinuation<String, Never>?
    let model = Translator(clipboard: board) { input, _, _ in
      if input == "fail" { throw TranslationError("offline") }
      return await withCheckedContinuation { pending = $0 }
    }
    model.text = " "
    model.submit()
    XCTAssertFalse(model.busy)
    model.text = "old"
    model.submit()
    for _ in 0..<100 where pending == nil { try await Task.sleep(for: .milliseconds(5)) }
    XCTAssertNotNil(pending)
    model.text = "fail"
    model.submit()
    pending?.resume(returning: "stale")
    for _ in 0..<100 where model.busy { try await Task.sleep(for: .milliseconds(5)) }
    XCTAssertEqual(model.error, "offline")
    XCTAssertEqual(model.result, "")
    XCTAssertEqual(board.string(forType: .string), "existing")
  }
}
