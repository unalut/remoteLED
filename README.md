<p align="center">
  <img src="assets/banner.png" width="100%" alt="RemoteLED — Bluetooth RGB LED Controller" />
</p>

# RemoteLED — Bluetooth RGB LED Controller for macOS

> **No dead batteries. No missing remotes. Everything right at your fingertips.**

You get an RGB LED strip and create the exact ambiance you imagined for your room — only to end up constantly looking for the tiny remote or replacing its battery. With **RemoteLED**, your LED strip lives right in the macOS menu bar so you can access it effortlessly and customize colors, brightness, and effects on the fly.

A native macOS menu bar app and companion CLI tool for **MELK-OA21**, **LotusLantern**, and **ELK-BLEDOM** Bluetooth Low Energy (BLE) RGB LED strips.

## Screenshots

<p align="center">
  <img src="assets/screenshots/color.png" width="31%" alt="RemoteLED Color Tab — Spectrum, Brightness, Presets and Favorites" />
  &nbsp;
  <img src="assets/screenshots/effects.png" width="31%" alt="RemoteLED Effects Tab — 10 Built-In Effects and Hardware IC Mode" />
  &nbsp;
  <img src="assets/screenshots/settings.png" width="31%" alt="RemoteLED Settings Tab — Bluetooth Scan, Calibration, Protocol and Sleep Timer" />
</p>

## Features

- **Menu Bar App (`RemoteLED.app`):** Custom live-glowing LED strip icon in the macOS menu bar showing active color or rainbow effect mode.
- **Color & Dimming:** Interactive 2D spectrum pad, 1%–100% brightness slider, 5 quick presets, `#RRGGBB` hex input, and 6 persistent favorites.
- **10 Color-Accurate Effects & IC Modes:** Smooth fades (*RGB Fade*, *Red–Blue Fade*, *Green–Blue Fade*, *Ocean Wave*), *RGB Jump*, pulses, and strobes with adjustable speed, plus direct Hardware IC Mode (0–233) access.
- **Hardware Calibration:** Configurable RGB/GRB/BGR channel order with built-in Red/Green/Blue test buttons and selectable power protocol (`Auto`, `MELK-OA21`, `ELK-BLEDOM`, `MELK Alt`).
- **Launch at Login & Sleep Timer:** Built-in macOS `LaunchAgent` toggle, automatic BLE reconnect after Mac sleep, and 15m / 30m / 60m sleep timer.
- **Companion CLI (`remoteled`):** Forwards commands seamlessly to the running menu bar app over IPC, or connects directly over BLE when the app is closed.

## Installation

### Option 1: Download Prebuilt Release (Recommended)

Download the latest Universal binary (`arm64` + `x86_64`, **macOS 13 Ventura or later**) from [GitHub Releases](https://github.com/unalut/remoteLED/releases/latest):

- **`RemoteLED-1.0.0-universal.dmg`**: Open the disk image and drag **RemoteLED.app** into **Applications**.
- **`RemoteLED-1.0.0-universal.zip`**: Includes `RemoteLED.app`, the `remoteled` CLI, and `./install.sh` for one-command installation to `/Applications` and your `PATH`:
  ```bash
  unzip RemoteLED-1.0.0-universal.zip
  cd RemoteLED-1.0.0
  ./install.sh
  ```

> **First-Launch Gatekeeper Note:** Prebuilt releases are ad-hoc signed without an Apple Developer notarization ticket. If macOS warns on first launch, Right-click (or Control-click) **RemoteLED.app → Open**, or run `xattr -cr /Applications/RemoteLED.app` in Terminal (`./install.sh` clears the quarantine attribute automatically).

> **First-Launch Bluetooth Permission:** macOS will prompt for Bluetooth permission on first launch. Choose **Allow** (or enable **RemoteLED** under **System Settings > Privacy & Security > Bluetooth**).

### Option 2: Build & Install from Source

Requires Xcode Command Line Tools (`swiftc`) on **macOS 13 Ventura or later**. Builds a **Universal binary** (`arm64` + `x86_64`):

```bash
git clone https://github.com/unalut/remoteLED.git
cd remoteLED
./install.sh
```

- Run `./install.sh --uninstall` to remove the installed app, CLI binary, and matching `LaunchAgent`.
- Or build and run in-place without installing globally:
  ```bash
  ./build.sh
  open RemoteLED.app
  ```
- To build distribution archives (`.dmg`, `.zip`, and `SHA256SUMS.txt`) into `dist/`:
  ```bash
  ./package.sh
  ```

## Menu Bar Controls

- **Left-click:** Opens the control popover (*Color*, *Effects*, *Settings*).
- **Right-click:** Quick menu to toggle power, pick preset colors, reconnect, open *About RemoteLED*, or quit.

## Color Channel Calibration

Some RGB LED strips wire green/red/blue channels in a different order. To calibrate:
1. Open the **Settings** tab in `RemoteLED.app`.
2. Click **Test Red**, **Test Green**, and **Test Blue**.
3. If colors appear swapped, select the matching order (e.g. `GRB` or `BRG`) under **Color Channel Order**; your selection is saved automatically.

## CLI Reference (`remoteled`)

> If you built locally with `./build.sh` without running `./install.sh`, use `./remoteled` from the repository directory.

```bash
remoteled scan                       # List nearby supported BLE LED devices
remoteled on                         # Turn LED strip on
remoteled off                        # Turn LED strip off
remoteled color ff0088               # Set hex color
remoteled color warm                 # Set named color (warm, red, green, blue, ...)
remoteled brightness 80              # Set brightness (0–100)
remoteled effect fade-rgb --speed 60 # Start built-in effect with speed
remoteled effects                    # List all effect slugs and hex IDs
remoteled demo                       # Cycle Red -> Green -> Blue -> Warm White
remoteled raw 7e0004f00001ff00ef     # Send raw 9-byte BLE packet
remoteled autostart on               # Enable launch at login (on | off | status)
remoteled about                      # Open the About RemoteLED window
```

Additional flags: `--device <name-or-uuid>`, `--order <rgb|grb|...>`, `--protocol <auto|melk|elk|melkAlt>`, `--speed <0-100>`, `--direct`, `--verbose`.

## Troubleshooting

- **Power On/Off does not respond:** Open **Settings > Power Protocol** and switch between `Auto (MELK + ELK)`, `MELK-OA21 (0x01)`, `ELK-BLEDOM (0xF0)`, or `MELK Alt (0x07)`.
- **Device not found:** Make sure the LED strip is powered via USB and disconnect any phone app (such as LotusLantern) that may currently hold the single BLE connection.

---

## 💖 Support & Sponsorship

If any of my projects save you time or make your workflow better, consider supporting their development and maintenance as much as you want...

**[Sponsor @unalut on GitHub Sponsors](https://github.com/sponsors/unalut)**

You can also support the project by starring the repository, reporting bugs, or submitting PRs! Thanks in advance :)

---

## 👨‍💻 Author & Credits

Developed with ❤️ by **Utku Ünal**  
**SUMA Berlin** — [www.sumaberlin.de](https://www.sumaberlin.de)

---

## 📄 License

Copyright © 2026 **Utku Ünal** · [SUMA Berlin](https://www.sumaberlin.de)

This project is licensed under the [GNU General Public License v3.0 (GPL-3.0)](LICENSE).  
You are free to use, study, modify, and build RemoteLED from source under the terms of the GPLv3, while any distributed derivatives must remain open-source under the same license. Commercial / dual-licensing inquiries can be directed via [sumaberlin.de](https://www.sumaberlin.de).
