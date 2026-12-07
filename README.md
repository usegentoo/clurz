# clurz

A fast terminal UI (TUI) for real-time display color calibration, hardware saturation control, color temperature adjustment, per-channel RGB gain, and backlight brightness across **Wayland (`LilithWM` / `wlroots`)** and **X11 (`vxwm`, `dwm`, `i3`)**.

## Features

- **Real-Time Hardware Color Saturation (`0%` - `200%`)**:
  - **LilithWM (Wayland)**: Programs a 3x3 Rec. 709 Color Transformation Matrix (`CTM`) directly into the DRM CRTC hardware via `libdrm`, working even during fullscreen direct scanout.
  - **X11 (`vxwm`)**: Applies 3x3 CTM matrices via `xrandr --ctm` (with fallback to `nvidia-settings` and `ddcutil`).
- **Color Temperature & RGB Gain**: Live Kelvin temperature (`1500K` - `10000K`) and independent R/G/B multipliers (`0.10` - `1.00`) via `wlr-gamma-control` (`wl-gammarelay-rs` / `gammastep`) on Wayland or `xrandr` on X11.
- **Screen Brightness**: Direct `/sys/class/backlight/*` control on laptops and `ddcutil` VCP support for external displays.
- **Profile Persistence**: Save profiles to `~/.config/clurz/profile.json` and auto-restore saturation on login via `~/.local/state/clurz/ctm`.

## Dependencies (Arch Linux)

```bash
sudo pacman -S rust cargo libdrm wayland wlroots0.19 wl-gammarelay-rs xorg-xrandr ddcutil
```

## Download & Installation

1. **Clone and build `clurz`:**
   ```bash
   git clone [https://github.com/](https://github.com/)<your-username>/clurz.git
   cd clurz
   make && sudo make install
   ```

2. **Patch and install `LilithWM` for hardware DRM CTM support:**
   ```bash
   ./scripts/patch-lilith.sh ~/lilithtest
   ```
   Log out of `LilithWM` completely and log back in so `/usr/local/bin/lilith` reloads in memory.

3. **Verify full support:**
   ```bash
   clurz --check
   ```

## Controls

| Key | Action |
| :--- | :--- |
| `Up` / `Down` | Select slider (Saturation, Temp, R/G/B, Brightness) |
| `Left` / `Right` | Adjust selected value |
| `1`-`9` / `Tab` | Switch display |
| `D` | Re-scan displays |
| `R` | Reset colors to defaults (`100%` / `6500K`) |
| `S` / `Shift+L` | Save / Load `~/.config/clurz/profile.json` |
| `q` / `Esc` | Quit (keeps active hardware CTM applied) |
