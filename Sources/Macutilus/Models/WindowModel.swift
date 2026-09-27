import AppKit

@MainActor
final class WindowModel: ObservableObject {
    @Published private(set) var tabs: [BrowserTab]
    @Published var activeTabID: UUID
    weak var undoManager: UndoManager?

    init(initial: Location) {
        let tab = BrowserTab(location: initial)
        tabs = [tab]
        activeTabID = tab.id
        tab.window = self
    }

    var activeTab: BrowserTab {
        tabs.first { $0.id == activeTabID } ?? tabs[0]
    }

    func newTab(_ location: Location? = nil, activate: Bool = true) {
        let tab = BrowserTab(location: location ?? activeTab.location)
        tab.window = self
        if let index = tabs.firstIndex(where: { $0.id == activeTabID }) {
            tabs.insert(tab, at: index + 1)
        } else {
            tabs.append(tab)
        }
        if activate { activeTabID = tab.id }
    }

    func close(_ tab: BrowserTab) {
        guard tabs.count > 1 else {
            NSApp.keyWindow?.performClose(nil)
            return
        }
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        tabs.remove(at: index)
        if tab.id == activeTabID {
            activeTabID = tabs[min(index, tabs.count - 1)].id
        }
    }

    func closeActiveTab() { close(activeTab) }

    func closeOtherTabs(than tab: BrowserTab) {
        tabs = [tab]
        activeTabID = tab.id
    }

    func selectTab(offset: Int) {
        guard let index = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
        let next = (index + offset + tabs.count) % tabs.count
        activeTabID = tabs[next].id
    }
}
