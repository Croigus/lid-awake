# LidAwake

A tiny macOS menu bar app that keeps your Mac awake when the lid is closed —
so you can SSH in, run a headless process, or use it as a mini-server without
the display sleeping.

## What it does

- **Left-click** the menu bar icon: toggles awake / normal mode.
- **Right-click**: opens a menu with status, battery level, auto-sleep toggle,
  and login-at-startup.
- **Auto-sleep safety net**: when battery drops to 15% (configurable) and a
  passwordless `sudo` rule is installed, it lets the Mac sleep so it suspends
  cleanly instead of dying.

The icon is a coffee cup (sleeping) or a filled cup (awake). No terminal, no
server, no visible window — just sits in the menu bar.

## Build

```bash
./build.sh
# → ~/Applications/LidAwake.app
```

Requires `swiftc` (Xcode command-line tools). macOS 13+ on Apple Silicon.

## Install

```bash
cp -r ~/Applications/LidAwake.app /Applications/
# Optional: add a passwordless sudo rule so the auto-sleep safety net works
echo "$(whoami) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep *" \
  | sudo tee /etc/sudoers.d/lidawake
```

## Files

- `src/main.swift` — the entire app (~200 lines). Menu bar icon, toggle,
  battery monitoring, auto-sleep timer, login-at-startup.
- `build.sh` — compiles and codesigns into a `.app` bundle.

## License

MIT. See [LICENSE](LICENSE).
