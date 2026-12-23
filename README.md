<div align="center">

# Lumania Shell

**A desktop shell for Arch Linux / Hyprland, built with Quickshell.**

[![Arch Linux](https://img.shields.io/badge/Arch%20Linux-1793D1?style=for-the-badge&logo=archlinux&logoColor=white)](https://archlinux.org)
[![Hyprland](https://img.shields.io/badge/Hyprland-58E1FF?style=for-the-badge&logo=hyprland&logoColor=black)](https://hyprland.org)
[![Quickshell](https://img.shields.io/badge/Quickshell-QML-41CD52?style=for-the-badge&logo=qt&logoColor=white)](https://quickshell.org)
[![Rust](https://img.shields.io/badge/Rust-helpers-CE422B?style=for-the-badge&logo=rust&logoColor=white)](#)
[![Omarchy](https://img.shields.io/badge/Omarchy-supported-1E1E2E?style=for-the-badge)](https://omarchy.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow?style=for-the-badge)](#license)

<img src="assets/showcase.gif" alt="Lumania Shell showcase" width="100%">

<a href="https://buymeacoffee.com/rover01"><img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-FFDD00?style=for-the-badge&logo=buymeacoffee&logoColor=black" alt="Buy me a coffee"></a>

[Features](#features) · [Getting started](#getting-started) · [Commands](#controlling-it-from-the-terminal) · [Configuration](#configuration)

</div>

---

## Features

Lumania runs on **any Arch Linux / Hyprland** setup (and also works as an Omarchy bar plugin). It wraps your screen in a thin frame with a set of pop-out panels ("notches") on its edges:

| Where | File | What it does |
| --- | --- | --- |
| Top center | `qml/DynamicIsland.qml` | Clock, now-playing media (MPRIS) with album art, controls and an audio visualizer, notifications |
| Top left | `qml/TopLeftNotch.qml` | Power menu: lock, logout, suspend, reboot, shutdown |
| Top right | `qml/TopRightNotch.qml` | System tray |
| Workspaces | `qml/WorkspaceNotch.qml` | Hyprland workspace switcher |
| Bottom center | `qml/BottomSearchNotch.qml` | App launcher / search |
| Bottom left | `qml/WallpaperNotch.qml` | Wallpaper picker; shell colors follow the wallpaper |
| Bottom right | `qml/ControlCenterNotch.qml` | Wi-Fi, Bluetooth, volume, brightness, battery, power profile |

The wallpaper tone also drives the keyboard backlight where the hardware exposes writable RGB (see [Keyboard backlight sync](#keyboard-backlight-sync)).

Entry point is `qml/IslandBar.qml` (loaded via `standalone/shell.qml` on vanilla Arch, or registered as the Omarchy bar plugin `lumania.island` in `manifest.json`).

## Repository layout

```
lumania shell/
├── qml/               # Quickshell UI: frame, island, notches, windows
├── standalone/        # standalone Arch Linux / Hyprland entry point & shims
├── bin/               # runtime executables (native helpers + launcher wrappers)
├── src/               # Rust sources for the native helpers
├── app/               # GPUI settings & updates app (Cargo project)
├── manifest.json      # Omarchy plugin manifest (bar entry point)
├── assets/            # screenshots and logo
├── packaging/         # .desktop entry
└── build.sh           # rebuilds every native helper into bin/
```

## Requirements

- **Arch Linux** with Hyprland and Quickshell (works standalone or on Omarchy)
- PipeWire (for the visualizer)
- `rustc` (only to rebuild the helpers)
- `python3` (for `lumania-focus`, `lumania-call-status`, and the fallback local icon index)
- Optional (standalone Arch): `hyprpaper` (wallpaper applying), `hyprsunset` or `wlsunset` (night light), `wf-recorder` (screen recording), `zen-lock` or `hyprlock` (lock button), and a terminal emulator (`ghostty`, `kitty`, `foot`, or `alacritty`) for `Terminal=true` apps
- Optional: `ydotool` and `jq` for the island's hang-up button (`lumania-call-cut`). It clicks Discord's Disconnect button, so it currently works only with Discord in its default layout.

## Getting started

### Option A: Standalone Arch Linux / Hyprland

Clone the repo and link the QML files, standalone shims, and `bin/` into your Quickshell config:

```bash
git clone https://github.com/rover-001/lumania-shell.git
cd lumania-shell

mkdir -p ~/.config/quickshell/lumania
ln -s "$PWD"/qml/* "$PWD"/standalone/* ~/.config/quickshell/lumania/
ln -s "$PWD"/bin ~/.config/quickshell/bin
```

Start the shell:

```bash
quickshell -c lumania
```

To launch it automatically on login, add this to `~/.config/hypr/hyprland.conf`:

```ini
exec-once = quickshell -c lumania
```

### Option B: Omarchy plugin

Install from the Omarchy plugin marketplace (or straight from git):

```bash
omarchy plugin add https://github.com/rover-001/lumania-shell.git --enable
```

This clones the plugin into `~/.config/omarchy/plugins/lumania.island` and makes it the active bar. Plugins land disabled until you enable them, so you can drop `--enable` and read the code first, then run `omarchy plugin enable lumania.island`.

### Helpers

Prebuilt binaries ship for both `x86_64` and `aarch64` under `bin/<arch>/` (with automatic `uname -m` dispatchers at `bin/lumania-*`):
- `bin/lumania-vis` reads audio from PipeWire and drives the visualizer
- `bin/lumania-colors` picks accent colors from the current wallpaper
- `bin/lumania-status` reports Wi-Fi, Bluetooth and battery state to the control center

`bin/lumania-keyboard` is a plain bash helper (no build step) that pushes the wallpaper tone onto the keyboard backlight.

The shell calls them from its own `bin/` folder, wherever it is installed. To rebuild them from source (after editing a `.rs` file):

```bash
./build.sh
```

**Settings and updates:** open the Lumania moon icon in the top-right tray. **Removing (Omarchy):** `omarchy plugin remove lumania.island`.

### (Optional) Launcher scripts & keybindings

```bash
mkdir -p ~/.local/bin
# Point LUMANIA_DIR at your clone (or ~/.config/omarchy/plugins/lumania.island)
for s in lumania-search lumania-wallpaper lumania-focus; do
  ln -sf "$LUMANIA_DIR/bin/$s" ~/.local/bin/$s
done
```

`~/.config/hypr/hyprland.conf`:

```ini
bind = SUPER, SPACE, exec, lumania-search
bind = SUPER CTRL, SPACE, exec, lumania-wallpaper
```

### Restarting the shell

- **Standalone Arch:** `pkill quickshell; quickshell -c lumania &`
- **Omarchy:** `omarchy restart shell`

## Controlling it from the terminal (Omarchy)

```bash
omarchy-shell lumania.search toggle
omarchy-shell lumania.wallpaper toggle   # also: next, prev
omarchy-shell lumania.control toggle
omarchy-shell lumania.control status wifi   # or bluetooth, audio
```

## Configuration

Colors, frame thickness, corner radii and panel sizes live in `qml/FrameConfig.qml` and `~/.config/omarchy/lumania.json` (managed via Lumania Settings or the tray menu). Set `dynamicWallpaperColor: false` to use the fixed `borderColor` / `textColor` instead of wallpaper-derived colors.

After editing, restart the shell (`pkill quickshell; quickshell -c lumania &` on standalone Arch, or `omarchy restart shell` on Omarchy). If you change a `.rs` file, re-run `./build.sh`.

## Dynamic Island widgets & now-playing

Both options are configurable in **Lumania Settings** (`lumania-settings`) and the **tray menu** (saved in `~/.config/omarchy/lumania.json` and applied live):

- **Now Playing Display (`showNowPlaying`)**: Toggle whether the resting island shows album art and the audio visualizer. When `false`, the resting island keeps showing the clock/timer/widgets while media playback and hover controls remain available.
- **Island Widgets (`islandWidgets`)**: Ordered array of `{ "id": "<widget-id>", "enabled": true }` entries. Any enabled Omarchy `bar-widget` plugin (`barWidgetRegistry`) can be added, disabled, or reordered into the island's resting bar and expanded hover page.

### Island Widget Extension API

Custom island-native widgets can also be placed in `~/.config/omarchy/lumania-widgets/<widget-id>/Widget.qml` with an optional `manifest.json`:

```json
{
  "id": "my.island-widget",
  "name": "My Widget",
  "description": "Compact status item",
  "category": "Tools",
  "slot": "both"
}
```

`slot` may be `"resting"`, `"expanded"`, or `"both"` (default). Widgets receive standard Omarchy `BarWidget` properties (`bar`, `moduleName`, `settings`, `fixedEdge`) plus an `island` context object (`color`, `textColor`, `mutedColor`, `fontFamily`, `iconFont`, `borderThickness`, `isHovered`, `frameConfig`, `run(cmd)`). Omarchy `bar-widget` plugins can declare the same `lumaniaIsland: { "slot": "...", "title": "..." }` metadata under `barWidget` in their `manifest.json`.

## Keyboard backlight sync

`qml/KeyboardColorSync.qml` pushes the same tone the frame and island use (`activeBorderColor`) onto the keyboard backlight. Turn it off with `syncKeyboardColor: false` in `qml/FrameConfig.qml`.

Keyboards are not interchangeable, so all hardware knowledge lives in the `lumania-keyboard` helper. On start the shell asks it `--probe`, and if the answer is "nothing writable here" the backlight is never touched:

| Backend | Hardware | How |
| --- | --- | --- |
| `omen4zone` | HP OMEN 4-zone RGB (`omen-rgb-keyboard` driver) | writes `rgb_zones/all`; auto-detected, udev grants the `input` group |
| `multicolor` | LED-class `*kbd*` backlight with red/green/blue channels | writes `multi_intensity`; auto-detected |
| `openrgb` | Any board OpenRGB supports (external keyboards) | opt-in: `LUMANIA_KEYBOARD_BACKEND=openrgb` |
| `brightness` | Monochrome backlights with no color channel | opt-in: `LUMANIA_KEYBOARD_BACKEND=brightness`, brightness follows the tone's luminance |

OpenRGB and brightness are opt-in because the first drives every device OpenRGB manages and the second has no hue to drive, so the shell will not take them over unasked. Export the variable somewhere the shell sees it (`~/.config/uwsm/env`, `~/.config/hypr/hyprland.conf` `env =`, or `~/.config/environment.d/`):

```bash
LUMANIA_KEYBOARD_BACKEND=openrgb
LUMANIA_KEYBOARD_OPENRGB_DEVICE=0   # optional; default drives all OpenRGB devices
LUMANIA_KEYBOARD_TARGET=/sys/class/leds/rgb:kbd_backlight   # optional; force a node
```

Check what a machine reports:

```bash
~/.config/omarchy/plugins/lumania.island/bin/lumania-keyboard --probe
```

Brightness is respected: the OMEN driver scales the tone by the keyboard's own brightness, so screen-following dimming keeps working. Wallpaper switches coalesce into one hardware write (~350 ms debounce), and an identical tone is never rewritten. A board that is not supported is polled every 15 s, so plugging in a supported keyboard lights it up without restarting the shell.

## Support

If you like Lumania Shell, you can support development here:

<a href="https://buymeacoffee.com/rover01"><img src="https://img.buymeacoffee.com/button-api/?text=Buy%20me%20a%20coffee&emoji=%E2%98%95&slug=rover01&button_colour=FFDD00&font_colour=000000&font_family=Inter&outline_colour=000000&coffee_colour=ffffff" alt="Buy me a coffee" height="45"></a>

## License

MIT, see [LICENSE](LICENSE).
