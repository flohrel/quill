# quill

A Quickshell-based desktop shell for the [niri](https://github.com/YaLTeR/niri)
Wayland compositor: a status bar with a control center, system popups and a
notification daemon, themed Gruvbox Material.

![quill: the bar with the control center open](docs/img/hero.png)

## Features

- **Bar:** niri workspaces with app-aware icons, clock and calendar, system
  tray (StatusNotifierItem host with themed context menus), and quick status
  icons. Click any bar icon to jump straight from one popup to another.
- **Control center:** Wi-Fi, Bluetooth, airplane mode, caffeine (idle
  inhibitor) and do-not-disturb toggles; brightness and volume sliders;
  mic mute.
- **Network hub:** wired and Wi-Fi in one place (scan, connect, passwords,
  details, forget), plus VPN status and connect/disconnect for
  NetworkManager VPN profiles.
- **Wi-Fi hotspot:** share the wired connection from the network hub; phones
  join by QR code and rejoin by themselves next time. It stops when the cable
  stays out, and the Wi-Fi radio goes back as it was.
- **Airplane mode** that remembers which radios you kept on, with an IPC
  toggle for a key bind.
- **Bluetooth:** device list, pairing, connect/disconnect.
- **Battery and power:** battery details, power profiles, and a fullscreen
  power menu (sleep, restart, shut down, log out) with keyboard shortcuts.
- **Per-app volume mixer:** one card per app, per-tab/stream sliders, mute
  buttons, and two layouts (`cards` or compact `rows`).
- **Media:** a now-playing pill next to the clock (title · artist,
  play/pause, next) for every MPRIS player; click it for a stack of all
  players — one expanded with seek and times, the rest compact.
- **Notification daemon:** popup cards with a countdown, actions, duplicate
  collapsing, do-not-disturb (with a bar indicator), and a history panel for
  catching up. Timed-out notifications stay open in the history panel until
  you act on or clear them (quill advertises the `persistence` capability),
  so tools waiting on a notification (e.g. `notify-send -w` / `-A`) wait
  until then.
- **Keybind cheatsheet:** every niri bind on one screen, grouped by the
  `// ===== Section =====` comments in your niri config, in balanced
  columns; start typing to filter. Opens over IPC from a key bind.
- Event-driven services (D-Bus, udev, NetworkManager, PipeWire) — no polling
  loops.

## Requirements

- niri, [Quickshell](https://quickshell.org) 0.3.2, Qt 6 (`qt6-declarative`
  tools for tests and lint)
- NetworkManager (`nmcli`), BlueZ (`bluetoothctl`), UPower,
  power-profiles-daemon, PipeWire
- `brightnessctl` and `udevadm` for the brightness slider (the first device
  under `/sys/class/backlight` is used); `loginctl` and `swaylock` for the
  power menu; `swww` + ImageMagick (`magick`) for the power menu's blurred
  backdrop (optional); `busctl` to detect another notification daemon
- `qrencode` (optional) for the hotspot's QR code; without it the page shows
  only the name and password
- A [Nerd Font](https://www.nerdfonts.com) for glyphs
- CMake and a C++ toolchain to build the niri IPC plugin

## Install & run

```sh
git clone --recursive https://github.com/flohrel/quill.git
cd quill
make plugin        # builds vendor/qml-niri into build/qml/Niri
./quill-launch.sh  # run it
```

Autostart from your niri config:

```kdl
spawn-at-startup "/path/to/quill/quill-launch.sh"
```

Useful niri binds (quill exposes these over Quickshell IPC). Avoid binding
airplane mode to a laptop's own Wi-Fi key (`XF86WLAN`): with
`CONFIG_RFKILL_INPUT=y` the kernel toggles Wi-Fi on that key too, so it would
act twice.

```kdl
binds {
    Mod+Shift+A { spawn "qs" "ipc" "-p" "/path/to/quill" "call" "airplane" "toggle"; }
    Mod+N    { spawn "qs" "ipc" "-p" "/path/to/quill" "call" "notifications" "toggleDnd"; }
    Mod+Shift+N { spawn "qs" "ipc" "-p" "/path/to/quill" "call" "notifications" "toggleHistory"; }
    Mod+Escape { spawn "qs" "ipc" "-p" "/path/to/quill" "call" "power" "toggle"; }
    Mod+Shift+Slash { spawn "sh" "-c" "qs ipc -p /path/to/quill call cheatsheet toggle || niri msg action show-hotkey-overlay"; }
}
```

The keybind cheatsheet reads your niri config (`$NIRI_CONFIG`, else
`$XDG_CONFIG_HOME/niri/config.kdl`, following `include` lines) each time it
opens. Binds without a `hotkey-overlay-title` get a label from their action;
`hotkey-overlay-title=null` hides a bind, as in niri's own overlay. The
`|| niri msg …` fallback shows niri's overlay when quill isn't running.

Volume keys: `wpctl set-volume @DEFAULT_AUDIO_SINK@` changes the default
output's own level (the row under the mixer's master), not the master. To
make the keys move the master slider, bind them to quill's master; the
`|| wpctl …` fallback keeps them working when quill isn't running.

```kdl
binds {
    XF86AudioRaiseVolume allow-when-locked=true { spawn "sh" "-c" "qs ipc -p /path/to/quill call audio masterStep 0.05 || wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"; }
    XF86AudioLowerVolume allow-when-locked=true { spawn "sh" "-c" "qs ipc -p /path/to/quill call audio masterStep -0.05 || wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"; }
    XF86AudioMute        allow-when-locked=true { spawn "sh" "-c" "qs ipc -p /path/to/quill call audio toggleMasterMute || wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"; }
}
```

quill becomes your notification daemon when `org.freedesktop.Notifications`
is free. If another daemon already owns it, quill leaves it alone and logs a
warning; set `notifications.enabled: false` in `config/Config.qml` to turn
quill's daemon off.

### Hotspot and your firewall

NetworkManager gives hotspot clients addresses in `10.42.0.0/24` and adds its
own rules, but a firewall that drops by default still blocks them: they join
and get no internet. Allow these from that subnet:

- incoming UDP 53 and 67, and TCP 53 (DNS and address renewal);
- forwarded traffic, with replies (established, related) let back in.

While a full-tunnel VPN is connected, hotspot clients go out through it too.

## Configuration

Everything lives in [`config/Config.qml`](config/Config.qml): geometry,
timeouts, and options such as `mixer.layout` (`"cards"` | `"rows"`),
`notifications.countdown` (`"bar"` | `"border"` | `"none"`), the media
pill's `media.*` sizes (or `modules.media: false` to turn it off), workspace
glyphs and tray click routing. Colors are in
[`config/GruvboxMaterial.qml`](config/GruvboxMaterial.qml). Edit, and
Quickshell hot-reloads.

## Architecture

Three layers, deliberately separated:

- `bar/` — presentation: the panel, pills, popup overlays and notification
  cards.
- `services/` — system integration: QML singletons wrapping NetworkManager,
  UPower, BlueZ, PipeWire and niri IPC, with pure-logic `.js` helpers.
- `tests/` — QtTest suites over the pure layer. Because logic lives in plain
  QML/JS and Quickshell/niri are quarantined at the edges
  (`services/NiriService.qml` is the only file importing the niri plugin),
  the suite runs headless in milliseconds — locally and
  [in CI](.github/workflows/ci.yml) — without a compositor.

## Development

```sh
make test                    # all QtTest suites (any failure fails the run)
make lint                    # qmllint over tracked QML
./quill-test.sh 120          # fused launcher for risky live tests
```

Hard-won platform notes (NetworkManager property bounce, BlueZ pairing without
an agent, Nerd Font glyph handling, safe live-testing of a shell that owns
your screen) are in [CLAUDE.md](CLAUDE.md). Changes land through pull
requests; see [CHANGELOG.md](CHANGELOG.md) for releases.

## License

[MIT](LICENSE)
