import SwiftUI

struct HistoryDrawer: View {
  @ObservedObject var model: Translator
  @ObservedObject var history: History
  @FocusState private var searching: Bool

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        Image(systemName: "clock.arrow.circlepath").foregroundStyle(.tint)
        if history.confirmingClear {
          Text("Delete all translations and drafts on this Mac?")
          Spacer()
          Button("Cancel") { history.confirmingClear = false }
          Button("Clear all", role: .destructive) { history.clear() }
            .foregroundStyle(.red)
        } else if history.searching {
          TextField("Search translations and drafts", text: $history.query)
            .textFieldStyle(.plain).focused($searching).onAppear { searching = true }
          Button("Done") {
            history.searching = false
            history.query = ""
          }
        } else {
          Text("History").font(.headline)
          Text("On this Mac").foregroundStyle(.secondary)
          Spacer()
          Button {
            history.searching = true
          } label: {
            Image(systemName: "magnifyingglass")
          }
          .help("Search history (⌘F)")
          Button {
            history.confirmingClear = true
          } label: {
            Image(systemName: "trash")
          }
          .help("Clear history").disabled(history.entries.isEmpty)
        }
        Button {
          history.close()
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }
        .help("Close history (Esc)")
      }
      .padding(.horizontal, 16).frame(height: 44)
      Divider()
      if history.entries.isEmpty {
        Text(
          history.query.isEmpty ? "Your translations and drafts will appear here." : "No matches"
        )
        .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollViewReader { reader in
          ScrollView {
            LazyVStack(spacing: 0) {
              ForEach(history.entries, id: \.persistentModelID) { entry in
                row(entry)
                Divider().padding(.horizontal, 12)
              }
            }
          }
          .onChange(of: history.selection) { _, id in
            if let id { reader.scrollTo(id) }
          }
        }
      }
      Divider()
    }
    .buttonStyle(.plain)
    .background(.background.opacity(0.55))
  }

  private func row(_ entry: HistoryEntry) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 7) {
        Text(entry.mode.source)
        Image(systemName: "arrow.right")
        Text(entry.mode.target)
        if entry.mode == .fixGerman { Image(systemName: "wrench.fill").help("Fix German") }
        if entry.prettify { Text("Prettify").foregroundStyle(.secondary) }
        if entry.answer == nil { Text("Draft").foregroundStyle(.secondary) }
        Text(entry.created, format: .dateTime.month(.abbreviated).day().hour().minute())
          .foregroundStyle(.secondary).font(.caption)
        Spacer()
        Button {
          model.restore(entry)
        } label: {
          Label("Restore", systemImage: "arrow.uturn.backward")
        }
        .foregroundStyle(.tint).help("Restore original and saved result (Return)")
        Button {
          history.remove(entry)
        } label: {
          Image(systemName: "trash").foregroundStyle(.secondary)
        }
        .help("Delete this entry")
      }
      .font(.system(size: 13, weight: .medium)).padding(.horizontal, 10).frame(height: 26)
      line(entry, text: AttributedString(entry.original), original: true)
      if let answer = entry.answer {
        let display =
          entry.mode == .fixGerman
          ? Corrections.highlight(answer, comparedTo: entry.original) : AttributedString(answer)
        line(entry, text: display, original: false)
          .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 9))
          .padding(.leading, 14)
      }
    }
    .padding(.horizontal, 10).padding(.vertical, 9)
    .contentShape(Rectangle())
    .onTapGesture { history.selection = entry.persistentModelID }
    .overlay(alignment: .leading) {
      if history.selection == entry.persistentModelID {
        Capsule().fill(.tint).frame(width: 3).padding(.vertical, 10)
      }
    }
  }

  private func line(_ entry: HistoryEntry, text: AttributedString, original: Bool) -> some View {
    let copied = model.historyCopy == Translator.HistoryCopy(entry: entry, original: original)
    return HStack(alignment: .firstTextBaseline, spacing: 8) {
      if !original { Image(systemName: "arrow.turn.down.right").foregroundStyle(.tint) }
      Text(text).font(.system(size: 16)).lineLimit(5).frame(
        maxWidth: .infinity, alignment: .leading)
      Button {
        history.selection = entry.persistentModelID
        model.copyHistory(entry, original: original)
      } label: {
        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
          .font(.system(size: 12, weight: .medium)).frame(width: 64)
      }
      .foregroundStyle(original ? Color.secondary : Color.accentColor)
      .help(original ? "Copy original (⇧⌘C)" : "Copy result (⌘C)")
    }.padding(.horizontal, 10).padding(.vertical, 8)
  }
}
