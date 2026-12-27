# Macutilus

A Nautilus (GNOME Files) inspired file manager for macOS with support for tabs, searches, cut/paste operations, and sFTP.

![Mandatory Screenshot](macutilus.png)
## Build & run

Requires macOS 14+ and Xcode / Swift 6.

```sh
scripts/build-app.sh --run        # release build → build/Macutilus.app, then launch
scripts/build-app.sh debug --run  # debug build
```

Copy `build/Macutilus.app` to `/Applications` to keep it. To show the Trash, grant
Macutilus **Full Disk Access** (System Settings › Privacy & Security).

## Release build

```sh
scripts/release.sh
```

Produces a universal (Apple Silicon + Intel), optimized, stripped app in `dist/`, packaged as
`Macutilus-<version>.dmg` and `.zip`. The debug symbols are kept separately in
`Macutilus-<version>.dSYM` for reading crash reports; don't ship it. The version comes from
`CFBundleShortVersionString` in `Resources/Info.plist`.

Without a Developer ID the app is ad-hoc signed, and macOS on other computers will refuse to
open it until the user clicks **Open Anyway** in System Settings › Privacy & Security. To
ship it without that warning (requires a paid Apple Developer account):

```sh
# once: store notarization credentials (use an app-specific password)
xcrun notarytool store-credentials macutilus --apple-id you@example.com --team-id TEAMID

DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=macutilus scripts/release.sh
```

### Publishing on GitHub

Pushing a version tag makes GitHub Actions test, build and publish a release with the `.dmg`
and `.zip` (see `.github/workflows/release.yml`). Set `CFBundleShortVersionString` in
`Resources/Info.plist` first and commit it; the tag must match.

```sh
git push origin main
git tag v0.1.0
git push origin v0.1.0
```

## Features

- Header bar with back/forward, breadcrumb path bar (click empty space or ⌘L to type a path), search, view toggle, view options and main menu
- Sidebar: Recent, Starred, Home, standard folders, Trash, your bookmarks (reorderable) and mounted devices with eject
- Icon grid (Adwaita-style folders, Quick Look thumbnails, zoom with ⌘-scroll / pinch / ⌘± ) and a sortable list view
- Tabs, multiple windows
- Copy / cut / paste (interoperates with Finder), drag & drop (⌥ to force copy), rename, batch rename (Nautilus-style templates with numbering, or Midnight Commander-style masks like `*.jpg` → `*.jpeg`, with live conflict preview), new folder, trash, delete permanently, empty trash, all with undo
- Background operations with a progress popover
- Search: instant filter of the current folder plus recursive Spotlight results
- Quick Look with Space, Open With, Open in Terminal, Properties, star files, copy path

## Keyboard shortcuts

Nautilus's Ctrl shortcuts map to ⌘ on the Mac.

| Action | Keys |
| --- | --- |
| Open | Return, ⌘↓ |
| Parent folder | Backspace, ⌘↑ |
| Back / Forward | ⌘[ / ⌘] |
| Location entry | ⌘L |
| Search | ⌘F or start typing (Esc to close) |
| From the search to the files | ↓, Return |
| New tab / close tab | ⌘T / ⌘W |
| Next / previous tab | ⇧⌘] / ⇧⌘[ |
| New folder | ⇧⌘N |
| Rename (batch rename with several selected) | F2 |
| Move to Trash | ⌘⌫, Delete (fn⌫) |
| Delete permanently | ⌥⌘⌫ |
| Cut / Copy / Paste / Move here | ⌘X / ⌘C / ⌘V / ⌥⌘V |
| Quick Look | Space |
| Icons / List | ⌘1 / ⌘2 |
| Show hidden files | ⇧⌘. |
| Zoom | ⌘= / ⌘- / ⌘0 |
| Bookmark location | ⌘D |
| Properties | ⌘I |
| Home / Desktop / Documents / Downloads / Recent | ⇧⌘H / ⇧⌘D / ⇧⌘O / ⌥⌘L / ⇧⌘R |

Type letters in a view to jump to a matching file.

## Tests

```sh
swift test
```

## Development hooks

- `MACUTILUS_START=/some/path` opens the first window at that path.
- `MACUTILUS_SNAPSHOT=/tmp/shot.png` (and optional `MACUTILUS_SNAPSHOT_DELAY=4`) writes a PNG of the window after launch.
