import AppKit
import Combine

@MainActor
final class Translator: ObservableObject {
  let history: History
  private var unsaved = false
  @Published var text = "" {
    didSet {
      if text != oldValue {
        unsaved = true
        invalidate()
      }
    }
  }
  @Published var mode = Mode.englishToGerman {
    didSet {
      unsaved = true
      invalidate()
    }
  }
  @Published var prettify = false {
    didSet {
      unsaved = true
      invalidate()
    }
  }
  @Published private(set) var result = ""
  @Published private(set) var display = AttributedString()
  @Published private(set) var busy = false
  @Published private(set) var copied = false
  @Published private(set) var error: String?
  private var request: Task<Void, Never>?
  private var feedback: Task<Void, Never>?
  private let translate: (String, Mode, Bool) async throws -> String
  private let clipboard: NSPasteboard

  init(
    history: History? = nil,
    clipboard: NSPasteboard = .general,
    translate: @escaping (String, Mode, Bool) async throws -> String = Claude.translate
  ) {
    self.history = history ?? History()
    self.clipboard = clipboard
    self.translate = translate
  }

  private func invalidate() {
    request?.cancel()
    request = nil
    feedback?.cancel()
    historyCopy = nil
    result = ""
    display = AttributedString()
    busy = false
    copied = false
    error = nil
  }

  func saveDraft() {
    if unsaved && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      history.record(text, mode: mode, prettify: prettify)
    }
    unsaved = false
  }

  func dismiss() {
    saveDraft()
    history.close()
    history.finishClosing()
    text = ""
    mode = .englishToGerman
    unsaved = false
  }

  func restore(_ entry: HistoryEntry) {
    saveDraft()
    history.close()
    mode = entry.mode
    prettify = entry.prettify
    text = entry.original
    unsaved = false
    if let answer = entry.answer { show(answer) }
  }

  private func show(_ answer: String) {
    display =
      mode == .fixGerman
      ? Corrections.highlight(answer, comparedTo: text) : AttributedString(answer)
    result = answer
  }

  func submit() {
    guard !busy, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    invalidate()
    history.close()
    let entry = history.record(text, mode: mode, prettify: prettify)
    unsaved = false
    busy = true
    request = Task {
      do {
        try Task.checkCancellation()
        let answer = try await translate(text, mode, prettify)
        try Task.checkCancellation()
        history.complete(entry, with: answer)
        show(answer)
        copy()
      } catch {
        if Task.isCancelled { return }
        self.error = error.localizedDescription
      }
      busy = false
      request = nil
    }
  }

  @Published private(set) var historyCopy: HistoryCopy?

  struct HistoryCopy: Equatable {
    let entry: HistoryEntry
    let original: Bool
  }

  func copyHistory(_ entry: HistoryEntry, original: Bool) {
    guard let value = original ? entry.original : entry.answer else { return }
    feedback?.cancel()
    copied = false
    clipboard.clearContents()
    guard clipboard.setString(value, forType: .string) else {
      error = "Couldn’t copy the text."
      return
    }
    historyCopy = HistoryCopy(entry: entry, original: original)
    feedback = Task {
      try? await Task.sleep(for: .seconds(1.5))
      if !Task.isCancelled { historyCopy = nil }
    }
  }

  func copy() {
    guard !result.isEmpty else { return }
    feedback?.cancel()
    historyCopy = nil
    clipboard.clearContents()
    copied = clipboard.setString(result, forType: .string)
    error = copied ? nil : "Couldn’t copy the result. Try Copy again."
    feedback = Task {
      try? await Task.sleep(for: .seconds(1.5))
      if !Task.isCancelled { copied = false }
    }
  }
}
