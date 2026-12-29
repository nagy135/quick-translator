import Foundation
import SwiftData

@Model
final class HistoryEntry {
  var created: Date
  var original: String
  var answer: String?
  var direction: Int
  var prettify: Bool

  var mode: Mode { Mode(rawValue: direction) ?? .germanToEnglish }

  init(text: String, mode: Mode, prettify: Bool) {
    created = Date()
    original = text
    direction = mode.rawValue
    self.prettify = prettify
  }
}

@MainActor
final class History: ObservableObject {
  @Published private(set) var entries: [HistoryEntry] = []
  @Published private(set) var isOpen = false
  @Published var query = "" { didSet { filter() } }
  @Published var selection: PersistentIdentifier?
  @Published var searching = false
  @Published var confirmingClear = false
  @Published private(set) var error: String?
  private var all: [HistoryEntry] = []
  private var container: ModelContainer?

  static func local() -> History {
    let directory = URL.applicationSupportDirectory.appending(
      path: "io.github.nagy135.quick-translator")
    return History(url: directory.appending(path: "History.sqlite"))
  }

  // Tests use an isolated memory store unless a temporary URL is supplied.
  init(url: URL? = nil) {
    do {
      let configuration: ModelConfiguration
      if let url {
        try FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(),
          withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        configuration = ModelConfiguration(url: url, cloudKitDatabase: .none)
      } else {
        configuration = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
      }
      container = try ModelContainer(for: HistoryEntry.self, configurations: configuration)
      container?.mainContext.autosaveEnabled = false
    } catch {
      self.error = "Couldn’t open local history."
    }
  }

  func toggle() {
    if isOpen {
      close()
      return
    }
    if !query.isEmpty { query = "" }
    isOpen = true
    load()
  }

  func close() {
    isOpen = false
    searching = false
    confirmingClear = false
  }

  // Keep the visible rows intact until the panel finishes sliding shut.
  func finishClosing() {
    guard !isOpen, !all.isEmpty || !query.isEmpty else { return }
    all = []
    query = ""
  }

  private func load() {
    guard isOpen, let context = container?.mainContext else { return }
    do {
      all = try context.fetch(
        FetchDescriptor<HistoryEntry>(sortBy: [
          SortDescriptor(\.created, order: .reverse)
        ]))
      filter()
    } catch {
      self.error = "Couldn’t load local history."
    }
  }

  private func filter() {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    entries =
      term.isEmpty
      ? all
      : all.filter {
        $0.original.localizedCaseInsensitiveContains(term)
          || $0.answer?.localizedCaseInsensitiveContains(term) == true
      }
    selection = entries.first?.persistentModelID
  }

  var selected: HistoryEntry? { entries.first { $0.persistentModelID == selection } }

  func move(_ step: Int) {
    guard let index = entries.firstIndex(where: { $0.persistentModelID == selection }) else {
      return
    }
    selection = entries[min(max(0, index + step), entries.count - 1)].persistentModelID
  }

  @discardableResult
  func record(_ text: String, mode: Mode, prettify: Bool) -> HistoryEntry? {
    guard let context = container?.mainContext else { return nil }
    let entry = HistoryEntry(text: text, mode: mode, prettify: prettify)
    context.insert(entry)
    save()
    return entry
  }

  func complete(_ entry: HistoryEntry?, with answer: String) {
    // Deleting an in-flight submission must not bring it back on completion.
    guard let entry, entry.modelContext != nil else { return }
    entry.answer = answer
    save()
  }

  func remove(_ entry: HistoryEntry) {
    container?.mainContext.delete(entry)
    save()
  }

  func clear() {
    confirmingClear = false
    for entry in all { container?.mainContext.delete(entry) }
    save()
  }

  private func save() {
    guard let context = container?.mainContext else { return }
    do {
      try context.save()
      error = nil
    } catch {
      context.rollback()
      self.error = "Couldn’t update history. Check available storage."
    }
    load()
  }
}
