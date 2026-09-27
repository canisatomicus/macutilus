import SwiftUI

struct TabBarView: View {
    @ObservedObject var window: WindowModel

    var body: some View {
        HStack(spacing: 4) {
            ForEach(window.tabs) { tab in
                TabChip(tab: tab, isActive: tab.id == window.activeTabID,
                        onSelect: { window.activeTabID = tab.id },
                        onClose: { window.close(tab) },
                        onCloseOthers: { window.closeOtherTabs(than: tab) })
            }
            Button { window.newTab() } label: {
                Image(systemName: "plus").frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .help("New Tab")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
    }
}

private struct TabChip: View {
    @ObservedObject var tab: BrowserTab
    let isActive: Bool
    let onSelect: () -> Void
    let onClose: () -> Void
    let onCloseOthers: () -> Void
    @State private var hovering = false

    var body: some View {
        ZStack {
            HStack(spacing: 5) {
                if tab.isLoading {
                    ProgressView().controlSize(.mini)
                }
                Text(tab.location.title)
                    .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 26)

            HStack {
                Spacer()
                if hovering || isActive {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.borderless)
                    .help("Close Tab")
                }
            }
            .padding(.trailing, 6)
        }
        .frame(maxWidth: .infinity, minHeight: 28)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(isActive ? Adw.activeTab : (hovering ? Adw.hover : .clear)))
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Close Tab", action: onClose)
            Button("Close Other Tabs", action: onCloseOthers)
        }
        .dropDestination(for: URL.self) { urls, _ in tab.handleDrop(urls, onto: nil) }
    }
}
