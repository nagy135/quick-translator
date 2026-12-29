import AppKit
import Carbon.HIToolbox
import SwiftUI

private struct PanelView: View {
  @ObservedObject var model: Translator
  @ObservedObject var history: History
  let expandedHeight: CGFloat
  let layoutChanged: (CGFloat) -> Void
  @State private var editorHeight: CGFloat = 0
  @FocusState private var focused: Bool

  var body: some View {
    VStack(spacing: 0) {
      // Keep the list at its final size so rows slide into view without reflowing.
      Color.clear.frame(minHeight: 0, idealHeight: 0, maxHeight: .infinity)
        .overlay {
          GeometryReader { space in
            let height = max(0, expandedHeight - editorHeight)
            HistoryDrawer(model: model, history: history)
              .frame(height: height)
              // Keep a second click from hitting a moving restore or delete button.
              .allowsHitTesting(history.isOpen && space.size.height >= height - 1)
          }
        }
        .clipped()
        .contentShape(Rectangle())
        .accessibilityHidden(!history.isOpen)
      // Leave space for the history header and a row even with a long translation.
      editor
        .frame(maxHeight: expandedHeight - min(170, expandedHeight * 0.4))
        .fixedSize(horizontal: false, vertical: true)
        .background {
          GeometryReader { proxy in
            Color.clear
              .onChange(of: proxy.size.height, initial: true) { _, height in
                editorHeight = height
                layoutChanged(height)
              }
              .onChange(of: history.isOpen) { _, _ in layoutChanged(proxy.size.height) }
          }
        }
    }
    .frame(width: PanelLayout.width)
    .clipShape(RoundedRectangle(cornerRadius: 18))
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.13)))
  }

  private var editor: some View {
    VStack(spacing: 0) {
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        Image(systemName: "character.bubble").foregroundStyle(.secondary)
        TextField("Type or paste text", text: $model.text, axis: .vertical)
          .textFieldStyle(.plain)
          .lineLimit(1...(expandedHeight < 460 ? 3 : 7))
          .focused($focused)
          .onAppear { focused = true }
          .onChange(of: history.isOpen) { _, open in focused = !open }
        Button {
          history.toggle()
        } label: {
          HStack(spacing: 5) {
            Image(systemName: "clock.arrow.circlepath").font(.system(size: 16))
            key("⌘H")
          }
          .padding(6)
          .contentShape(Rectangle())
          .background(
            history.isOpen ? Color.accentColor.opacity(0.15) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain).help("History (⌘H)")
      }
      .font(.system(size: 19))
      .padding(.horizontal, 20).padding(.vertical, 14).frame(minHeight: 62)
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
      if let error = model.error ?? history.error {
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

struct PanelLayout {
  static let width: CGFloat = 590
  let screen: NSRect

  var expandedFrame: NSRect {
    let margin = (screen.height * 0.2).rounded()
    return NSRect(
      x: (screen.midX - Self.width / 2).rounded(), y: screen.minY + margin,
      width: Self.width, height: screen.height - 2 * margin)
  }

  func frame(editorHeight: CGFloat, fraction: CGFloat) -> NSRect {
    let expanded = expandedFrame
    let restingTop = (screen.midY + screen.height * 0.18).rounded()
    let restingBottom = max(screen.minY, restingTop - editorHeight)
    let bottom = restingBottom + ((expanded.minY - restingBottom) * fraction).rounded()
    let top = restingTop + ((expanded.maxY - restingTop) * fraction).rounded()
    return NSRect(x: expanded.minX, y: bottom, width: Self.width, height: top - bottom)
  }
}

struct DrawerMotion {
  private var progress: CGFloat = 0
  private static let duration: TimeInterval = 0.21

  var fraction: CGFloat { progress * progress * (3 - 2 * progress) }

  // Reverse on the same timeline, including when the shortcut is pressed
  // several times before the next refresh.
  mutating func advance(open: Bool, elapsed: TimeInterval, reduceMotion: Bool) -> Bool {
    let target: CGFloat = open ? 1 : 0
    let step = max(0, elapsed) / Self.duration
    progress = reduceMotion ? target : min(1, max(0, progress + (open ? step : -step)))
    return progress == target
  }
}

final class TranslatorPanel: NSPanel {
  private let model: Translator
  private var editorHeight: CGFloat = 0
  private var panelLayout = PanelLayout(screen: .zero)
  private var motion = DrawerMotion()
  private var refresh: CADisplayLink?
  private var lastTimestamp: CFTimeInterval = 0
  override var canBecomeKey: Bool { true }

  init(history: History? = nil) {
    model = Translator(history: history ?? .local())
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
    let screen =
      (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
      ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
    panelLayout = PanelLayout(screen: screen)
    let host = NSHostingView(
      rootView: PanelView(
        model: model, history: model.history, expandedHeight: panelLayout.expandedFrame.height
      ) {
        [weak self] height in
        self?.requestLayout(editorHeight: height)
      })
    // Measure before disabling automatic sizing. From here on only the
    // panel adjusts its frame, including during drawer reversals.
    editorHeight = host.fittingSize.height
    host.sizingOptions = []
    contentView = host
    setFrame(panelLayout.frame(editorHeight: editorHeight, fraction: 0), display: false)
    makeKeyAndOrderFront(nil)
  }

  private func requestLayout(editorHeight: CGFloat) {
    self.editorHeight = editorHeight
    guard refresh == nil, isVisible else { return }
    lastTimestamp = CACurrentMediaTime()
    let link = displayLink(target: self, selector: #selector(updateFrame(_:)))
    refresh = link
    link.add(to: .main, forMode: .common)
  }

  @objc private func updateFrame(_ link: CADisplayLink) {
    guard refresh === link else { return }
    let finished = motion.advance(
      open: model.history.isOpen, elapsed: link.targetTimestamp - lastTimestamp,
      reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    lastTimestamp = link.targetTimestamp
    let next = panelLayout.frame(editorHeight: editorHeight, fraction: motion.fraction)
    if next != frame { setFrame(next, display: true) }
    if finished {
      link.invalidate()
      refresh = nil
      model.history.finishClosing()
    }
  }

  override func orderOut(_ sender: Any?) {
    refresh?.invalidate()
    refresh = nil
    motion = DrawerMotion()
    super.orderOut(sender)
    model.dismiss()
    contentView = nil
  }

  override func resignKey() {
    super.resignKey()
    if isVisible { orderOut(nil) }
  }

  private func historyShortcut(_ event: NSEvent) -> Bool {
    let history = model.history
    let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
    if event.keyCode == kVK_ANSI_H && mods == .command {
      if !event.isARepeat { history.toggle() }
      return true
    }
    guard history.isOpen else { return false }
    switch (Int(event.keyCode), mods) {
    case (kVK_Escape, []):
      if history.confirmingClear { history.confirmingClear = false } else { history.close() }
    case (kVK_ANSI_F, .command):
      history.confirmingClear = false
      history.searching = true
    case (kVK_UpArrow, []): history.move(-1)
    case (kVK_DownArrow, []): history.move(1)
    case (kVK_ANSI_C, .command), (kVK_ANSI_C, [.command, .shift]):
      if let entry = history.selected {
        model.copyHistory(entry, original: mods.contains(.shift) || entry.answer == nil)
      }
    case (kVK_Return, []), (kVK_ANSI_KeypadEnter, []):
      if !history.confirmingClear, let entry = history.selected { model.restore(entry) }
    default: return false
    }
    return true
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.contains(.command), historyShortcut(event) { return true }
    return super.performKeyEquivalent(with: event)
  }

  override func sendEvent(_ event: NSEvent) {
    guard event.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true
    else {
      super.sendEvent(event)
      return
    }
    if historyShortcut(event) { return }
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
