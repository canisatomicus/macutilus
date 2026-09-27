import SwiftUI

/// Adwaita-flavoured palette. Most tones are opacities of `.primary` so they adapt to dark mode.
enum Adw {
    static let accent = Color(hex: 0x3584E4)
    static let folderLight = Color(hex: 0x8CBAF2)
    static let folderDark = Color(hex: 0x438DE6)
    static let folderGlyph = Color(hex: 0x1A5FB4)
    static let star = Color(hex: 0xF6D32D)

    static let viewBackground = Color(nsColor: .textBackgroundColor)
    static let hover = Color.primary.opacity(0.06)
    static let selection = accent.opacity(0.28)
    static let fieldFill = Color.primary.opacity(0.07)
    static let activeTab = Color.primary.opacity(0.10)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// Blue Adwaita-style folder with an optional emblem for well-known folders.
struct AdwaitaFolderIcon: View {
    let glyph: String?
    let size: CGFloat

    var body: some View {
        ZStack {
            Image(systemName: "folder.fill")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(LinearGradient(colors: [Adw.folderLight, Adw.folderDark],
                                                startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(size > 24 ? 0.15 : 0), radius: 1, y: 1)
            if let glyph, size >= 32 {
                Image(systemName: glyph)
                    .font(.system(size: size * 0.26, weight: .semibold))
                    .foregroundStyle(Adw.folderGlyph.opacity(0.8))
                    .offset(y: size * 0.07)
            }
        }
        .frame(width: size, height: size)
    }
}

struct FileIconView: View {
    let item: FileItem
    let size: CGFloat
    @State private var thumbnail: NSImage?
    @Environment(\.displayScale) private var displayScale

    private var wantsThumbnail: Bool { !item.isDirectory && size >= 32 }

    var body: some View {
        Group {
            if item.isFolder {
                AdwaitaFolderIcon(glyph: SpecialFolders.glyph(for: item.url), size: size)
            } else if let image = thumbnail ?? ThumbnailCache.shared.cachedThumbnail(for: item, size: size) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.04))
                    .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
                    .padding(size * 0.04)
            } else {
                Image(nsImage: ThumbnailCache.shared.icon(for: item.url))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            }
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if item.isSymlink {
                Image(systemName: "arrow.up.forward.square.fill")
                    .font(.system(size: max(9, size * 0.2)))
                    .foregroundStyle(.white, .gray)
            }
        }
        .task(id: "\(item.url.path)|\(size)") {
            guard wantsThumbnail, thumbnail == nil else { return }
            thumbnail = await ThumbnailCache.shared.thumbnail(for: item, size: size, scale: displayScale)
        }
    }
}
