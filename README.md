# Nosy

A tiny macOS menu bar app that shows CPU, memory and disk usage. One Swift file, no dependencies.

- Four layouts: icons and numbers, text labels, stacked, bars
- Turns red at 85% CPU, or 90% memory or disk
- Click it for details and the top 5 processes by CPU and top 5 apps by memory
- Optional launch at login

## Install

Needs macOS 14 or later, on Apple silicon or Intel.

1. Download `Nosy.zip` from [Releases](https://github.com/PavelLaptev/Nosy/releases) and unzip it.
2. Move `Nosy.app` to your Applications folder and open it.
3. macOS will block it the first time, because the app isn't notarized by Apple. Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to Nosy.

The readings appear in the menu bar; there is no Dock icon. If you don't see them, they may be hidden behind the notch.

Nosy used to be called TrayStats. If you have the old app, quit it and delete it. Nosy keeps your layout, but you need to turn on Launch at Login again.

## Build and run

Needs macOS 14 or later and Xcode or its command line tools.

```bash
./build.sh && open Nosy.app
```

To print the readings once in the terminal:

```bash
./Nosy.app/Contents/MacOS/Nosy --print
```

To change the icon, edit `icon/AppIcon.icon` in Icon Composer, then run `icon/compile.sh` (needs Xcode 26 or later) and `build.sh`.

## How it measures

- **CPU and memory** are read every 2 seconds. Memory is app + wired + compressed, without cached files.
- **Top Memory** adds each app's helper processes together, using the same figure as Activity Monitor. It covers only apps running under your account, so it doesn't add up to the total.
- **Disk** is read once a minute and when the menu opens, because that reading is slow. Space macOS can clear counts as free.

## License

[MIT](LICENSE)
