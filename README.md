<div align="center">
  <img src="docs/assets/banner.png" alt="EvhOS — Obsidian Hyprland & Quickshell Desktop" width="880" />
</div>

<br />

<p align="center">
  <strong>Obsidian-themed, batteries-included Hyprland + Quickshell desktop shell &amp; dotfiles for Arch Linux.</strong>
</p>

<p align="center">
  <a href="https://github.com/ItzEvhyx/Evhos-dots/stargazers"><img src="https://badgen.net/github/stars/ItzEvhyx/Evhos-dots?icon=github&color=black" alt="GitHub stars" /></a>
  &nbsp;
  <a href="https://github.com/ItzEvhyx/Evhos-dots/releases"><img src="https://badgen.net/github/release/ItzEvhyx/Evhos-dots?icon=github&color=black" alt="Releases" /></a>
  &nbsp;
  <a href="LICENSE"><img src="https://badgen.net/github/license/ItzEvhyx/Evhos-dots?color=black" alt="License" /></a>
  &nbsp;
  <img src="https://img.shields.io/badge/Arch_Linux-CachyOS_%7C_EndeavourOS-111111?logo=archlinux&logoColor=white" alt="Arch Linux" />
  &nbsp;
  <img src="https://img.shields.io/badge/Hyprland-Quickshell-111111?logo=wayland&logoColor=white" alt="Hyprland + Quickshell" />
</p>

<p align="center">
  <a href="#previews">Previews</a> ·
  <a href="#features">Features</a> ·
  <a href="#included-core-apps">Core Apps</a> ·
  <a href="#installation">Installation</a> ·
  <a href="#configuring">Configuring</a> ·
  <a href="docs/KEYBINDS.md">Keybinds</a>
</p>

---

## Previews

| Desktop & Monochrome Dock | Live Desktop Preview (Workspace Overview) |
| :---: | :---: |
| ![EvhOS Desktop](docs/assets/previews/desktop.jpg) | ![Desktop Preview / Workspace Overview](docs/assets/previews/desktop-preview.jpg) |

| Built-in Screen Recorder (`SUPER + R`) | Calendar, Weather & AI Usage Viewer |
| :---: | :---: |
| ![EvhOS Screen Recorder](docs/assets/previews/screen-recorder.jpg) | ![AI Usage Viewer & Calendar](docs/assets/previews/ai-usage.jpg) |

| Obsidian Control Center & Notifications | App, Files & Emoji Launcher (`SUPER`) |
| :---: | :---: |
| ![Control Center & Notifications](docs/assets/previews/system-panel.jpg) | ![EvhOS Launcher](docs/assets/previews/launcher.jpg) |

| Interactive Lockscreen & Widget Editor | Custom SDDM Obsidian Frame Login |
| :---: | :---: |
| ![Lockscreen Editor](docs/assets/previews/lockscreen-editor.jpg) | ![SDDM Obsidian Frame](docs/assets/previews/sddm-login.jpg) |

<details>
<summary><strong>More screenshots — EvhOS Settings &amp; Welcome Guide</strong></summary>
<br />
<p align="center">
  <img src="docs/assets/previews/settings-welcome.jpg" alt="EvhOS Settings Welcome" width="800" />
</p>
</details>

---

## Features

EvhOS ships the complete desktop shell experience out of the box—no hunting for scattered widgets or broken scripts:

- **Built-in Screen Recorder (`SUPER + R`)** — Hardware-accelerated Wayland screen recording powered by `gpu-screen-recorder` (with automatic `wf-recorder` fallback), PipeWire system audio capture, unobtrusive live pill HUD, and clickable *"Play recording"* notifications.
- **Live Desktop Preview & Presets (`SUPER + W` / 3-finger swipe up)** — Real-time Hyprland workspace overview (`grim` + `hyprctl`) with keyboard navigation, drag-to-rearrange workspaces, plus an interactive Desktop Preset editor.
- **AI Usage Viewer (Codex · Claude · Antigravity)** — Integrated rate-limit & quota monitor inside the top calendar panel supporting OpenAI Codex CLI (`codex app-server`) and Google Antigravity / Claude (`agy -p /usage`) with automatic caching and graceful empty states when CLIs are not signed in. See [docs/AI_USAGE.md](docs/AI_USAGE.md).
- **Native Rust Daemons & C++ QML Plugin** — Built automatically from source during installation:
  - `evhos-focusd` · `evhos-idled` · `evhos-kblocks` · `hypr-powerd` · `evhos-bluetooth`
  - `libevhnotesplugin.so` (native Qt6 C++ plugin for RichNotes in Quick Actions)
- **Smart Auto-Hide Bar & Floating Dock** — Top bar stays visible on empty workspaces and smoothly reveals on hover when windows are open (`evhos-bar-auto`), paired with a smart-hiding floating dock and 8 custom `EvhOs-*` icon packs fetched on install.
- **Full Boot-to-Desktop Aesthetic** — Includes custom **GRUB** (`evhos-obsidian`), **Plymouth** (`evhos`), and **SDDM** (`evhos-obsidian-frame`) themes so every stage from bootloader to desktop matches.
- **Conflict-Free Updates (Caelestia-Style Isolation)** — Managed shell and Hyprland Lua modules are symlinked cleanly while personal overrides live untouched in `~/.config/evhos/`.

---

## Included Core Apps

EvhOS installs **only** the applications essential for the shell and core desktop experience—leaving subjective choices (IDEs, messaging apps, gaming tools, and extra browsers) entirely up to you:

| Role | Included | Notes |
|---|---|---|
| **Browser** | [**Nimble**](https://github.com/ItzEvhyx/Nimble-browser) | Fetched from latest GitHub release with SHA-256 verification; set as default `http`/`https` handler |
| **File Manager** | [**Ski**](https://github.com/ilyamiro/Ski) | Built from source with the EvhOS translucency & recent-sort patch + XDG FileChooser portal + resident daemon |
| **Hyprland Settings** | **HyprMod** | Installed from AUR with EvhOS glass styling wrapper (`~/.local/bin/hyprmod`) |
| **Video Player** | **Celluloid** | Installed with tested `celluloid-x11` OpenGL/XWayland wrapper for reliable hardware acceleration |
| **Image Viewer** | **Loupe** | Clean GNOME image viewer wired as default for all `image/*` MIME types |
| **Terminal & Shell** | **Foot**, **Fish**, **Starship**, **Fastfetch** | Dynamic EvhOS palette greeting, `cava`, `btop`, `fuzzel`, `satty`, `pavucontrol` |

> [!NOTE]
> Subjective apps (Brave/Firefox/Chrome, VS Code/Cursor/Antigravity/Zed, Slack/Discord/Teams, Steam, dev SDKs) are **intentionally excluded** from installation.

---

## Installation

> [!IMPORTANT]
> **Arch & Arch-based distributions only** (Arch Linux, CachyOS, EndeavourOS, etc.) running **Hyprland**.

### One-Liner Install (Recommended)

Just like Serpantinum, run the self-bootstrapping installer from your terminal (as your normal user, not root):

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/ItzEvhyx/Evhos-dots/main/install/install.sh)"
```

### Manual Clone / Dry-Run Preview

```bash
git clone https://github.com/ItzEvhyx/Evhos-dots.git ~/.local/share/evhos-dots
cd ~/.local/share/evhos-dots

# Preview every action without modifying your system
./install/install.sh --plan

# Run full install
./install/install.sh
```

### Updating, Diagnostics & Uninstalling

Once installed, `evhos-dots` is linked into `~/.local/bin/evhos-dots`:

```bash
evhos-dots update       # Pull latest changes, rebuild native daemons, refresh symlinks
evhos-dots doctor       # Verify shell, recorder, desktop preview, AI usage, apps & themes
evhos-dots uninstall    # Remove managed symlinks and disable EvhOS user services
```

For installer flags (`--no-nimble`, `--no-ski`, `--sddm`, `--plymouth`, `--grub`, `--no-system-themes`, etc.) and troubleshooting, see [docs/INSTALL.md](docs/INSTALL.md).

---

## Configuring

> [!CAUTION]
> **Do not edit symlinked files inside `~/.config/hypr/hyprland/` or `~/.local/share/evhos/` directly**, as they are managed by the repository and will conflict with `evhos-dots update`.

Following the Caelestia override model, all personal customizations live in **user-owned files** that are seeded once and **never overwritten** by updates:

| File | Purpose |
|---|---|
| `~/.config/evhos/hypr-vars.lua` | Override default apps (`browser`, `terminal`, `fileExplorer`), gaps, blur, cursor, or keybind variables (see [`variables.lua`](dots/config/hypr/variables.lua)) |
| `~/.config/evhos/hypr-user.lua` | Custom Hyprland binds, monitor layouts, touchpad tuning, or window rules |
| `~/.config/hypr/hyprland-gui.lua` | Managed automatically by **HyprMod** GUI |
| `~/.config/evhos/settings.json` | Shell theme, bar/dock layout, idle timers, notifications, and widgets |
| `~/.config/evhos/user-config.fish` | Personal Fish aliases, paths, and shell functions |

Example `~/.config/evhos/hypr-vars.lua`:

```lua
return {
    workspaceSwipeFingers = 3,
    browser               = "nimble",
    terminal              = "foot",
    fileExplorer          = "ski",
    blurEnabled           = true,
}
```

---

## Default Keybinds

| Shortcut | Action |
|---|---|
| `SUPER` (tap) | Toggle EvhOS App / Files / Emoji Launcher |
| `SUPER + W` / 3-finger swipe up | Toggle **Desktop Preview** (Workspace Overview) |
| `SUPER + R` | Toggle **Screen Recorder** |
| `SUPER + N` | Toggle Control Center & Notification Panel |
| `SUPER + I` | Open EvhOS Settings |
| `SUPER + S` | Toggle Wallpaper Picker |
| `SUPER + E` | Open **Ski** File Manager |
| `SUPER + B` | Open **Nimble** Browser |
| `SUPER + T` | Open **Foot** Terminal |
| `SUPER + SHIFT + S` | Region screenshot to clipboard |
| `SUPER + SHIFT + T` | Screen OCR selection to clipboard |
| `SUPER + C` | Color picker (`hyprpicker -a`) |
| `SUPER + Left / Right` | Switch previous / next workspace |

Full shortcut reference: [docs/KEYBINDS.md](docs/KEYBINDS.md).

---

## Credits & Inspirations

- Desktop architecture and installer inspiration from [**Caelestia**](https://github.com/caelestia-dots/caelestia), [**Serpantinum**](https://github.com/ilyamiro/serpantinum), and [**illogical-impulse (end-4)**](https://github.com/end-4/dots-hyprland).
- [**Ski**](https://github.com/ilyamiro/Ski) file manager, [**HyprMod**](https://github.com/bluemancz/hyprmod), [**Quickshell**](https://quickshell.outfoxxed.me/), and [**Nimble**](https://github.com/ItzEvhyx/Nimble-browser).

---

## License

Licensed under the [GNU General Public License v3.0](LICENSE).
