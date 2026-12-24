# Installation Guide

EvhOS-dots targets **Arch Linux and Arch-based distributions** (CachyOS, EndeavourOS, Arch) using **Hyprland** (0.55+ Lua configuration support).

## Quick Install

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/ItzEvhyx/Evhos-dots/main/install/install.sh)"
```

The installer:
1. Checks that you are on an Arch-based distro and detects `paru` or `yay` (offering to install `paru-bin` if missing).
2. Installs missing official & AUR packages from [`packages/`](../packages/).
3. Compiles native Rust daemons (`evhos-focusd`, `evhos-idled`, `evhos-kblocks`, `hypr-powerd`, `evhos-bluetooth`) and the Qt6 C++ RichNotes plugin (`libevhnotesplugin.so`).
4. Builds patched **Ski** from `ilyamiro/Ski` + `integrations/ski/evhos.patch`, and downloads the latest SHA-256 verified **Nimble** release from `ItzEvhyx/Nimble-browser`.
5. Backs up any conflicting configs into `~/.local/state/evhos-dots/backups/<timestamp>/`, symlinks managed dotfiles, and seeds user-owned templates once.
6. Fetches the `evhos-assets.tar.zst` icon-pack & media bundle from GitHub Releases (`assets-v1`).
7. Enables EvhOS systemd user units and refreshes font/desktop caches.
8. Prompts to install the custom **Plymouth**, **GRUB**, and **SDDM** themes.

## CLI Options

| Flag | Description |
|---|---|
| `--plan` / `--dry-run` | Print every planned step without changing any files or packages |
| `-y` / `--yes` | Non-interactive mode |
| `--no-packages` | Skip pacman & AUR installation |
| `--no-build` | Skip building Rust daemons & RichNotes plugin |
| `--no-ski` | Skip building Ski |
| `--no-nimble` | Skip downloading Nimble |
| `--no-assets` | Skip fetching the `assets-v1` icon-pack archive |
| `--no-services` | Skip enabling systemd user units |
| `--system-themes` | Install Plymouth + GRUB + SDDM themes without prompting |
| `--no-system-themes` | Skip Plymouth, GRUB, and SDDM themes |
| `--plymouth` / `--grub` / `--sddm` | Select individual boot/login themes |

## Verification

Run the built-in doctor after installation:

```bash
evhos-dots doctor
```

## Publishing the Release Asset Bundle (Maintainer)

To package and upload the 8 `EvhOs-*` icon packs + startup audio to the `assets-v1` GitHub release:

```bash
./install/package-assets.sh --publish
```
