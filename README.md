# TrayStats

A tiny macOS menu bar app that shows CPU, memory and disk usage. One Swift file, no dependencies.

- Four layouts: icons and numbers, text labels, stacked, bars
- Turns red at 85% CPU, or 90% memory or disk
- Click it for details and the top 5 processes by CPU
- Optional launch at login

## Install

Needs macOS 14 or later, on Apple silicon or Intel.

1. Download `TrayStats.zip` from [Releases](https://github.com/PavelLaptev/TrayStats/releases) and unzip it.
2. Move `TrayStats.app` to your Applications folder and open it.
3. macOS will block it the first time, because the app isn't notarized by Apple. Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to TrayStats.

The readings appear in the menu bar; there is no Dock icon. If you don't see them, they may be hidden behind the notch.

## Build and run

Needs macOS 14 or later and Xcode or its command line tools.

```bash
./build.sh && open TrayStats.app
```

To print the readings once in the terminal:

```bash
./TrayStats.app/Contents/MacOS/TrayStats --print
```

To change the icon, edit `icon/AppIcon.icon` in Icon Composer, then run `icon/compile.sh` (needs Xcode 26 or later) and `build.sh`.

## How it measures

- **CPU and memory** are read every 2 seconds. Memory is app + wired + compressed, without cached files.
- **Disk** is read once a minute and when the menu opens, because that reading is slow. Space macOS can clear counts as free.

## License

[MIT](LICENSE)
