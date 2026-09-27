import SwiftUI

struct ContentView: View {
    @StateObject private var window: WindowModel
    @Environment(\.undoManager) private var undoManager

    init(initialURL: URL?) {
        let start = ProcessInfo.processInfo.environment["MACUTILUS_START"].map { URL(fileURLWithPath: $0) }
        let location = Location.at(initialURL ?? start ?? SpecialFolders.home)
        _window = StateObject(wrappedValue: WindowModel(initial: location))
    }

    var body: some View {
        let tab = window.activeTab
        NavigationSplitView {
            SidebarView(window: window, tab: tab)
                .navigationSplitViewColumnWidth(min: 170, ideal: 210, max: 320)
        } detail: {
            VStack(spacing: 0) {
                if window.tabs.count > 1 {
                    TabBarView(window: window)
                    Divider()
                }
                BrowserView(tab: tab)
                    .id(tab.id)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                NavigationButtons(tab: tab)
            }
            ToolbarItem(placement: .principal) {
                PathBar(tab: tab)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                OperationsButton()
                HeaderActions(window: window, tab: tab)
            }
        }
        .tint(Adw.accent)
        .focusedSceneObject(window)
        .onAppear { window.undoManager = undoManager }
        .onChange(of: undoManager) { _, manager in window.undoManager = manager }
    }
}
