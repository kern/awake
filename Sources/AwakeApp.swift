import Combine
import SwiftUI

@main
struct AwakeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene { Settings { EmptyView() } }
}

/// Uses NSStatusItem rather than MenuBarExtra because MenuBarExtra can't toggle on a plain click.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AwakeModel()
    private let popover = NSPopover()
    private var statusItem: NSStatusItem!
    private var subscriptions = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "Awake"
        let button = statusItem.button!
        button.target = self
        button.action = #selector(clicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        let host = NSHostingController(rootView: PanelView(model: model))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient

        model.$isOn.sink { isOn in
            button.image = EyeIcon.menuBar(isOn: isOn)
            button.toolTip = isOn ? "Awake is on. Click to let the Mac sleep." : "Awake is off. Click to keep the Mac awake."
        }.store(in: &subscriptions)

        // Never fail silently: an error opens the panel that explains it.
        model.$message.compactMap { $0 }.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.showPanel() }.store(in: &subscriptions)

        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            UserDefaults.standard.set(true, forKey: "hasLaunched")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.showPanel() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) { model.prepareToQuit() }

    /// Opening the app again from Finder or Spotlight shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showPanel()
        return false
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            popover.isShown ? popover.close() : showPanel()
        } else {
            popover.close()
            model.toggle()
        }
    }

    private func showPanel() {
        guard !popover.isShown, let button = statusItem.button else { return }
        model.refresh()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }
}
