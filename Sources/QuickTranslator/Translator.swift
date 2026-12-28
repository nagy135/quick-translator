import AppKit
import Combine

@MainActor
final class Translator: ObservableObject {
  @Published var text = "" { didSet { if text != oldValue { invalidate() } } }
  @Published var mode = Mode.germanToEnglish { didSet { invalidate() } }
  @Published var prettify = false { didSet { invalidate() } }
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
    clipboard: NSPasteboard = .general,
    translate: @escaping (String, Mode, Bool) async throws -> String = Claude.translate
  ) {
    self.clipboard = clipboard
    self.translate = translate
  }

  func invalidate() {
    request?.cancel()
    request = nil
    feedback?.cancel()
    result = ""
    display = AttributedString()
    busy = false
    copied = false
    error = nil
  }

  func submit() {
    guard !busy, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    invalidate()
    busy = true
    request = Task {
      do {
        try Task.checkCancellation()
        let answer = try await translate(text, mode, prettify)
        try Task.checkCancellation()
        display =
          mode == .fixGerman
          ? Corrections.highlight(answer, comparedTo: text) : AttributedString(answer)
        result = answer
        copy()
      } catch {
        if Task.isCancelled { return }
        self.error = error.localizedDescription
      }
      busy = false
      request = nil
    }
  }

  func copy() {
    guard !result.isEmpty else { return }
    feedback?.cancel()
    clipboard.clearContents()
    copied = clipboard.setString(result, forType: .string)
    error = copied ? nil : "Couldn’t copy the result. Try Copy again."
    feedback = Task {
      try? await Task.sleep(for: .seconds(1.5))
      if !Task.isCancelled { copied = false }
    }
  }
}
