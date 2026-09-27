import AppKit

@MainActor
final class VolumesModel: ObservableObject {
    static let shared = VolumesModel()

    struct Volume: Identifiable, Hashable {
        let url: URL
        let name: String
        let isEjectable: Bool
        let isInternal: Bool
        var id: URL { url }
        var systemImage: String { isInternal ? "internaldrive" : "externaldrive" }
    }

    @Published private(set) var volumes: [Volume] = []
    private var observers: [NSObjectProtocol] = []

    private init() {
        refresh()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                     NSWorkspace.didRenameVolumeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
    }

    func refresh() {
        let keys: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeIsEjectableKey,
                                      .volumeIsRemovableKey, .volumeIsInternalKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys,
                                                         options: [.skipHiddenVolumes]) ?? []
        volumes = urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            let ejectable = (values.volumeIsEjectable ?? false) || (values.volumeIsRemovable ?? false)
            return Volume(url: url.normalized,
                          name: values.volumeLocalizedName ?? url.lastPathComponent,
                          isEjectable: ejectable,
                          isInternal: values.volumeIsInternal ?? !ejectable)
        }
    }

    func eject(_ volume: Volume) {
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: volume.url)
        } catch {
            Dialogs.showError(title: "Unable to eject “\(volume.name)”", message: error.localizedDescription)
        }
    }
}
