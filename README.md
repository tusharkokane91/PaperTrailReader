<p align="center"><img src="assets/icon.png" width="112" alt="PaperTrail Reader icon"></p>

# PaperTrail Reader

A lightweight native macOS Markdown reader built with `AppKit` + `WKWebView`. No Electron, no web server, no external dependencies — just a small Objective-C app and a hand-written Markdown renderer.

## Features

- **Native macOS app** — AppKit window, `NSSplitViewController`, `WKWebView` for rendering.
- **Collapsible sidebar file tree** with live filter (shows all `.md` / `.markdown` files under the opened folder).
- **Live reload** — watches the open file and re-renders automatically on save, preserving scroll position.
- **Markdown rendering** — headings with anchor IDs, nested/ordered/task lists, tables with alignment, blockquotes, fenced code blocks, inline images (local and remote), inline styles, `<details>/<summary>`, `<sup>`/`<sub>`.
- **Syntax highlighting** — small built-in highlighter covering Kotlin/Java/JS/TS/Python/Swift/C-family plus shell/YAML/TOML/Ruby comment styles.
- **In-page find**, **zoom**, **back/forward history**, and a collapsible sidebar.
- **Theme selection** — **View → Theme → System / Light / Dark**. The choice is remembered across launches and applies to both the window chrome and the rendered page.
- **Universal binary** — builds as a single arm64 + x86_64 app.

## Requirements

- macOS 13 (Ventura) or newer
- Xcode Command Line Tools (`xcode-select --install`) — provides `clang` and the AppKit/WebKit SDKs

## Prebuilt builds

Tagged releases include a universal `PaperTrailReader.zip` built in CI. It is ad-hoc signed but **not notarized**, so on first launch macOS may refuse to open it. Either right-click the app → **Open**, or build from source.

## Build & Install

```sh
sh build_app.sh            # builds dist/PaperTrail Reader.app
sh build_app.sh --install  # builds and copies to /Applications
```

The build script produces a universal (arm64 + x86_64) app on Apple Silicon, ad-hoc signs the bundle, and needs only the Command Line Tools.

## Usage

- Launch from Spotlight or `/Applications/PaperTrail Reader.app`.
- Open a file or folder from Terminal:
  ```sh
  open -a "PaperTrail Reader" /path/to/file.md
  open -a "PaperTrail Reader" /path/to/folder
  ```
- Without arguments it opens the current working directory (or its parent, when given a file), and selects a starting document if one exists.

### Keyboard shortcuts

| Action | Shortcut |
| --- | --- |
| Open file or folder | `Cmd+O` |
| Reload | `Cmd+R` |
| Toggle sidebar | `Cmd+B` |
| Filter sidebar | `Cmd+L` |
| Find in page | `Cmd+F` |
| Back / Forward | `Cmd+[` / `Cmd+]` |
| Zoom in / out / reset | `Cmd+=` / `Cmd+-` / `Cmd+0` |

## Project layout

```
src/
  main.m               App delegate, sidebar, split view, web view, menus
  MarkdownRenderer.h   Renderer interface
  MarkdownRenderer.m   Markdown parser + HTML/CSS output + syntax highlighter
assets/
  AppIcon.icns         App icon used by the built bundle
  icon.png             Icon preview used in this README
tools/
  make_icon.m          Draws the icon with Core Graphics
  make_icon.sh         Regenerates assets/AppIcon.icns and icon.png
build_app.sh           Builds the .app bundle with clang
```

## Notes & limitations

- The syntax highlighter is heuristic and language-agnostic rather than a full lexer.
- Link targets are limited to `http`, `https`, `mailto`, `tel`, `file` and in-page anchors; image sources additionally allow `data:image/*`. Other schemes are dropped.
- Releases are not notarized (no Apple Developer certificate), so downloaded builds require a right-click → **Open** on first launch.

## License

MIT — see [LICENSE](LICENSE).
