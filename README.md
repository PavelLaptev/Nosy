# TrayStats

A tiny macOS menu bar app that shows CPU, memory and disk usage. One Swift file, no dependencies.

- Four layouts: icons and numbers, text labels, stacked, bars
- Turns red at 85% CPU, or 90% memory or disk
- Click it for details and the top 5 processes by CPU
- Optional launch at login

## Build and run

Needs macOS 14 or later and Xcode or its command line tools.

```bash
./build.sh && open TrayStats.app
```

To print the readings once in the terminal:

```bash
./TrayStats.app/Contents/MacOS/TrayStats --print
```

## How it measures

- **CPU and memory** are read every 2 seconds. Memory is app + wired + compressed, without cached files.
- **Disk** is read once a minute and when the menu opens, because that reading is slow. Space macOS can clear counts as free.
