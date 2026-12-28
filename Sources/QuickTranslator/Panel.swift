import AppKit
import Carbon.HIToolbox
import SwiftUI

private struct PanelView: View {
  @ObservedObject var model: Translator
  let resize: (CGFloat) -> Void
  @FocusState private var focused: Bool

  var body: some View {
    VStack(spacing: 0) {
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        Image(systemName: "character.bubble").foregroundStyle(.secondary)
        TextField("Type or paste text", text: $model.text, axis: .vertical)
          .textFieldStyle(.plain)
          .lineLimit(1...7)
          .focused($focused)
          .onAppear { focused = true }
      }
      .font(.system(size: 19))
      .padding(.horizontal, 20).padding(.vertical, 18).frame(minHeight: 62)
      if model.busy {
        Divider()
        HStack(spacing: 10) {
          ProgressView().controlSize(.small)
          Text(model.mode == .fixGerman ? "Correcting German…" : "Translating…")
          Spacer()
          Text("esc  Cancel")
        }
        .foregroundStyle(.secondary).padding(.horizontal, 20).frame(height: 48)
      }
      if !model.result.isEmpty {
        Divider()
        HStack(alignment: .top, spacing: 12) {
          Image(systemName: "arrow.turn.down.right").font(.title3)
            .foregroundStyle(.tint).padding(.top, 5)
          ViewThatFits(in: .vertical) {
            answer.fixedSize(horizontal: false, vertical: true)
            ScrollView { answer }
          }
          .frame(maxHeight: 220).padding(.vertical, 3)
          Button {
            model.copy()
          } label: {
            HStack(spacing: 5) {
              if model.copied {
                Label("Copied", systemImage: "checkmark")
              } else {
                Label("Copy", systemImage: "doc.on.doc")
                Text("⌘↩").font(.caption)
              }
            }.frame(width: 84)
          }.buttonStyle(.borderedProminent).controlSize(.large)
        }
        .padding(12)
        .background(Color.accentColor.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
        .padding(8)
      }
      if let error = model.error {
        Text(error).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 20).padding(.bottom, 12)
      }
      Divider()
      HStack(spacing: 20) {
        Button {
          model.mode = model.mode.next
          focused = true
        } label: {
          HStack(spacing: 6) {
            Text(model.mode.source)
            Image(systemName: "arrow.right")
            Text(model.mode.target + (model.mode == .fixGerman ? " 🔧" : ""))
            key("Tab")
          }
        }.help("Cycle translation direction and German correction")
        HStack(spacing: 6) {
          Toggle("Prettify", isOn: $model.prettify)
            .toggleStyle(.switch).controlSize(.small)
            .help("Make the result sound natural while keeping its meaning")
          key("⇧ Tab")
        }
        Spacer(minLength: 0)
        Button {
          model.submit()
        } label: {
          HStack(spacing: 6) {
            Text(model.mode.action)
            key("↩")
          }
        }.disabled(model.busy || model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      .buttonStyle(.plain).font(.system(size: 13, weight: .medium))
      .padding(.horizontal, 18).frame(height: 43)
    }
    .frame(width: 590).fixedSize(horizontal: false, vertical: true)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.13)))
    .background(
      GeometryReader { proxy in
        Color.clear.onChange(of: proxy.size.height, initial: true) { _, height in
          DispatchQueue.main.async { resize(height) }
        }
      })
  }

  private var answer: some View {
    Text(model.display).font(.system(size: 18)).textSelection(.enabled)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func key(_ name: String) -> some View {
    Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
      .padding(.horizontal, 5).frame(minWidth: 22, minHeight: 20)
      .background(.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
  }
}

final class TranslatorPanel: NSPanel {
  private let model = Translator()
  override var canBecomeKey: Bool { true }

  init() {
    super.init(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    title = "Quick Translator"
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    level = .floating
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
  }

  func show() {
    guard !isVisible else {
      makeKeyAndOrderFront(nil)
      return
    }
    let host = NSHostingView(
      rootView: PanelView(model: model) { [weak self] height in
        guard let self, self.isVisible, self.frame.height != height else { return }
        let top = self.frame.maxY
        self.setFrame(
          NSRect(x: self.frame.minX, y: top - height, width: 590, height: height), display: true)
      })
    contentView = host
    setContentSize(host.fittingSize)
    if let screen =
      (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
      ?? NSScreen.main)?.visibleFrame
    {
      setFrameTopLeftPoint(
        NSPoint(x: screen.midX - frame.width / 2, y: screen.midY + screen.height * 0.18))
    }
    makeKeyAndOrderFront(nil)
  }

  override func orderOut(_ sender: Any?) {
    super.orderOut(sender)
    model.invalidate()
    model.text = ""
    contentView = nil
  }

  override func resignKey() {
    super.resignKey()
    if isVisible { orderOut(nil) }
  }

  override func sendEvent(_ event: NSEvent) {
    guard event.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true
    else {
      super.sendEvent(event)
      return
    }
    let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
    switch (Int(event.keyCode), mods) {
    case (kVK_Escape, []):
      orderOut(nil)
      // Reopening via Keybind Launcher can activate the app even with a nonactivating
      // panel. Hiding it lets macOS return keyboard focus to the previous window.
      if NSApp.isActive { NSApp.hide(nil) }
    case (kVK_Tab, []): model.mode = model.mode.next
    case (kVK_Tab, .shift): model.prettify.toggle()
    case (kVK_Return, []), (kVK_ANSI_KeypadEnter, []): model.submit()
    case (kVK_Return, .command), (kVK_ANSI_KeypadEnter, .command): model.copy()
    case (kVK_Return, .shift):
      (firstResponder as? NSTextView)?.insertNewlineIgnoringFieldEditor(nil)
    default: super.sendEvent(event)
    }
  }
}
