import Carbon.HIToolbox
import SwiftUI

@MainActor final class Hotkey {
  static let shared = Hotkey()
  var ref: EventHotKeyRef?
  var handler: EventHandlerRef?
  var action: (() -> Void)?
  func register(_ code: Int, _ action: @escaping () -> Void) -> Bool {
    self.action = action
    if let ref {
      UnregisterEventHotKey(ref)
      self.ref = nil
    }
    if code < 0 { return true }
    if handler == nil {
      var kind = EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      InstallEventHandler(
        GetApplicationEventTarget(),
        { _, _, _ in
          Task { @MainActor in Hotkey.shared.action?() }
          return noErr
        }, 1, &kind, nil, &handler)
    }
    return RegisterEventHotKey(
      UInt32(code), UInt32(optionKey), EventHotKeyID(signature: 0x4249_4D50, id: 1),
      GetApplicationEventTarget(), 0, &ref) == noErr
  }
}
@main struct Bimpy: App {
  @StateObject private var store = Store()
  @AppStorage("lang") var lang = ""
  @AppStorage("hotkey") var hotkey = 49
  @Environment(\.openWindow) var open
  var body: some Scene {
    WindowGroup("bimpy", id: "main") {
      Workspace(store: store).frame(minWidth: 650, minHeight: 460)
        .onChange(of: hotkey, initial: true) { _, value in
          if !Hotkey.shared.register(
            value,
            {
              open(id: "quick")
              NSApp.activate(ignoringOtherApps: true)
            })
          {
            store.error = tr("Shortcut already in use")
          }
        }
        .onReceive(
          NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
        ) { _ in store.flush() }
    }.defaultSize(width: 1120, height: 752).windowStyle(.hiddenTitleBar)
      .commands {
        CommandGroup(replacing: .newItem) {
          Button(tr("New chat")) {
            NotificationCenter.default.post(name: .newChat, object: NSApp.keyWindow)
          }.keyboardShortcut("n")
          Button(tr("New window")) { open(id: "main") }.keyboardShortcut(
            "n", modifiers: [.command, .shift])
        }
      }
    Window("bimpy", id: "quick") {
      Workspace(store: store, quick: true).frame(minWidth: 480, minHeight: 300)
    }.defaultSize(width: 640, height: 420).windowStyle(.hiddenTitleBar).windowLevel(.floating)
      .defaultPosition(.center)
    MenuBarExtra("bimpy", systemImage: "bubble.left") {
      Button(tr("Quick chat")) {
        open(id: "quick")
        NSApp.activate(ignoringOtherApps: true)
      }
      Button(tr("New window")) {
        open(id: "main")
        NSApp.activate(ignoringOtherApps: true)
      }
      Divider()
      Button(tr("Quit Bimpy")) { NSApp.terminate(nil) }
    }
  }
}
extension Notification.Name { static let newChat = Notification.Name("bimpy.new") }
struct WindowReader: NSViewRepresentable {
  let report: (NSWindow?) -> Void
  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    DispatchQueue.main.async { report(view.window) }
    return view
  }
  func updateNSView(_ nsView: NSView, context: Context) {}
}
