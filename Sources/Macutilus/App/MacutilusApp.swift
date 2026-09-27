import SwiftUI
import AppKit

@main
struct MacutilusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup(for: URL.self) { $url in
            ContentView(initialURL: url)
                .frame(minWidth: 640, minHeight: 400)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1040, height: 660)
        .commands { AppCommands() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var zoomMonitor: Any?
    private var zoomAccumulator: CGFloat = 0

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Macutilus has its own tab bar.
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        zoomMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { [weak self] event in
            MainActor.assumeIsolated { self?.handleZoom(event) ?? event }
        }
        if let path = ProcessInfo.processInfo.environment["MACUTILUS_SNAPSHOT"] {
            let delay = Double(ProcessInfo.processInfo.environment["MACUTILUS_SNAPSHOT_DELAY"] ?? "") ?? 2.5
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { Self.snapshotKeyWindow(to: path) }
        }
    }

    /// Debug aid: renders the frontmost window (including the toolbar) to a PNG.
    private static func snapshotKeyWindow(to path: String) {
        guard let mainWindow = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && $0.sheetParent == nil }),
              let frameView = (mainWindow.attachedSheet ?? mainWindow).contentView?.superview,
              let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { return }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// ⌘/⌃ + scroll or pinch changes the icon size, like Ctrl+scroll in Nautilus.
    @MainActor
    private func handleZoom(_ event: NSEvent) -> NSEvent? {
        let settings = AppSettings.shared
        guard settings.viewMode == .grid else { return event }
        let delta: CGFloat
        if event.type == .magnify {
            delta = event.magnification * 5
        } else if !event.modifierFlags.isDisjoint(with: [.command, .control]) {
            delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 25 : event.scrollingDeltaY
        } else {
            return event
        }
        zoomAccumulator += delta
        if zoomAccumulator >= 1 {
            settings.zoomIn()
            zoomAccumulator = 0
        } else if zoomAccumulator <= -1 {
            settings.zoomOut()
            zoomAccumulator = 0
        }
        return nil
    }
}
