<img src="Assets/gulp.png" alt="Gulp Icon" width="100"/>

# Gulp

A simple macOS UI wrapper for [gallery-dl](https://github.com/mikf/gallery-dl) with history and log management.

Gallery-DL is a command-line program to download image galleries and collections from several image hosting sites, Gulp builds a simple and managed UI around it for ease of access.

## Installation

### Using Brew
```
brew install --cask mnk400/tap/gulp
```
> **Note:** The app is not notarized, so macOS blocks it the first time. Open it once, then go to System Settings > Privacy & Security and click Open Anyway, or run `xattr -cr /Applications/Gulp.app`.

### Using Releases
1. Download the latest `.dmg` from [Releases](../../releases)
2. Open the `.dmg` and drag Gulp to Applications
3. Install gallery-dl: `brew install gallery-dl`

> **Note:** The app is not notarized(I do not have an apple developer license), so macOS will show a warning on first launch. Right-click the app and select "Open", then go to System Settings > Privacy & Security > (Scroll Down) Click Open for Gulp or run `xattr -cr /Applications/Gulp.app` in the terminal before opening the app.

### Build from Source
1. Clone the repository
2. Open `Gulp.xcodeproj` in Xcode
3. Build and run (⌘R)

## Requirements

- macOS 26+
- [gallery-dl](https://github.com/mikf/gallery-dl) (`brew install gallery-dl`)

## Features

- Paste a link and press Return. If there's already a link on your clipboard, Gulp offers it.
- Live progress for the running download: files, total size, transfer rate, and a warning when a site goes quiet
- Every download in one list, named after what was downloaded rather than the site it came from
- Failed downloads explain why, with the full gallery-dl log one click away
- Supports all sites that gallery-dl supports
- App managed instance of gallery-dl's config.json

## Keyboard

| Key | Action |
| --- | --- |
| `↑` `↓` | Move through downloads |
| `Space` | Quick Look the downloaded files |
| `Return` | Open the download in Finder |
| `Delete` | Remove the download from history |
| `⌘C` | Copy the download's link |
| `⌘.` | Stop the running download |
| `Esc` | Clear the field, then the selection |

## Screenshots

<img src="Assets/window.webp" width="720" alt="Gulp's window with a list of finished downloads from Flickr, Pinterest, WikiArt, Imgur and Wikimedia">
<img src="Assets/logs.webp" width="480" alt="A failed download with its gallery-dl log open, and links to fix the config">

## License

MIT
