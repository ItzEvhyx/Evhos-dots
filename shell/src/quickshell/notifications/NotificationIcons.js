.pragma library

// Semantic & app icon resolver for EvhOS notifications (popups, single cards,
// expanded group members, and collapsed group headers).
//
// Resolution priority:
//   1. Explicit non-symbolic image file/URL (e.g. avatar, album art, thumbnail).
//   2. Installed desktop app icon via IconPacks / Quickshell.iconPath (skipping
//      dark GTK/Adwaita symbolic SVGs and generic system/status icon names).
//   3. Comprehensive semantic Nerd Font glyph (SymbolsNerdFontMono) + theme color role.

var SYSTEM_CATEGORY_APPS = {
    "system": true,
    "system settings": true,
    "settings": true,
    "preferences": true,
    "control center": true,
    "evhos": true,
    "evhos settings": true,
    "evhos updater": true,
    "power": true,
    "power manager": true,
    "power management": true,
    "battery": true,
    "charging": true,
    "charging settings": true,
    "upower": true,
    "network": true,
    "networkmanager": true,
    "nm-applet": true,
    "wifi": true,
    "wi-fi": true,
    "vpn": true,
    "cloudflare warp": true,
    "warp": true,
    "wireguard": true,
    "tailscale": true,
    "bluetooth": true,
    "blueman": true,
    "bluez": true,
    "audio": true,
    "volume": true,
    "sound": true,
    "pipewire": true,
    "pulseaudio": true,
    "brightness": true,
    "backlight": true,
    "display": true,
    "monitor": true,
    "calendar": true,
    "timer": true,
    "alarm": true,
    "clock": true,
    "pomodoro": true,
    "stopwatch": true,
    "ocr": true,
    "auto-extract": true,
    "clipboard": true,
    "cliphist": true,
    "evhos recorder": true,
    "screen recorder": true,
    "recorder": true,
    "recording": true,
    "screenshot": true,
    "desktop presets": true,
    "theme": true,
    "wallpaper": true,
    "hyprland": true,
    "hypr": true,
    "hypr configuration": true,
    "drawaction": true,
    "drawing": true,
    "notify-send": true,
    "systemd": true,
    "udiskie": true,
    "udisks": true,
    "disk": true,
    "disks": true,
    "storage": true,
    "usb": true,
    "printer": true,
    "cups": true,
    "polkit": true,
    "security": true,
    "firewall": true,
    "privacy": true,
    "focus": true,
    "wellbeing": true,
    "update": true,
    "updater": true,
    "system update": true,
    "arch-update": true,
    "cachy-update": true,
    "pacman": true,
    "weather": true,
    "night light": true,
    "blue light": true,
    "caffeine": true,
    "idle": true,
    "keyboard": true,
    "media": true,
    "music": true,
    "mail": true,
    "email": true,
    "download": true,
    "downloads": true,
    "files": true,
    "trash": true
};

var GENERIC_ICON_PREFIXES = [
    "battery", "ac-adapter", "power", "system-", "preferences-", "dialog-",
    "network-", "nm-", "bluetooth", "audio-", "volume", "microphone", "media-",
    "display-", "brightness", "video-display", "camera-", "scanner", "printer",
    "input-", "drive-", "media-removable", "media-flash", "usb", "harddisk",
    "x-office-calendar", "office-calendar", "calendar", "alarm", "appointment",
    "clock", "timer", "chronometer", "weather-", "mail-", "internet-mail",
    "security-", "changes-", "software-update", "system-software-update",
    "package-", "folder", "user-trash", "edit-copy", "edit-paste", "klipper",
    "clipboard", "emblem-", "info", "error", "warning", "important",
    "applications-system", "utilities-", "notifications", "notification-",
    "computer", "phone", "call-", "im-", "chat", "sync", "cloud",
    "airplane", "night-light", "caffeine", "sleep", "lock", "unlock"
];

function _str(v) {
    return (v === undefined || v === null) ? "" : String(v).trim();
}

function isSymbolicPath(p) {
    var lower = _str(p).toLowerCase();
    if (!lower) return false;
    return lower.indexOf("/symbolic/") !== -1 ||
           lower.indexOf("-symbolic.") !== -1 ||
           lower.endsWith("-symbolic");
}

function isGenericStatusIconName(name) {
    var lower = _str(name).toLowerCase();
    if (!lower) return false;
    if (lower.indexOf("/") !== -1) return false;
    if (lower.endsWith("-symbolic")) return true;
    for (var i = 0; i < GENERIC_ICON_PREFIXES.length; i++) {
        if (lower.indexOf(GENERIC_ICON_PREFIXES[i]) === 0) return true;
    }
    return false;
}

function isSystemCategoryApp(appName, displayName) {
    var a = _str(appName).toLowerCase();
    var d = _str(displayName).toLowerCase();
    if (!a && !d) return true;
    if (SYSTEM_CATEGORY_APPS[a] || SYSTEM_CATEGORY_APPS[d]) return true;
    // Catch variations like "System Settings", "Charging Settings", "Battery Monitor", etc.
    var combined = a + " " + d;
    if (/\b(settings|preferences|charging|battery|power|network|wi-?fi|vpn|bluetooth|audio|volume|brightness|recorder|screenshot|ocr|auto-extract|calendar|timer|alarm|wellbeing|focus|updater|update|presets|hypr|notify-send|clipboard|polkit|firewall)\b/.test(combined)) {
        return true;
    }
    return false;
}

function _toFileUrl(p) {
    var s = _str(p);
    if (!s) return "";
    if (/^(file|image|https?):\/\//.test(s)) return s;
    if (s.startsWith("/")) return "file://" + s;
    return "";
}

function _isEvhOsPackIcon(url) {
    var s = _str(url);
    return s.indexOf("/icons/EvhOs-") !== -1;
}

function resolveSemanticGlyph(info) {
    var iconName = _str(info.iconName || info.icon || info.iconPath).toLowerCase();
    var app = (_str(info.appName) + " " + _str(info.displayName)).toLowerCase();
    var summary = _str(info.summary).toLowerCase();
    var body = _str(info.body).toLowerCase();
    var text = app + " " + summary + " " + body;
    var urgency = (info.urgency !== undefined && info.urgency !== null) ? Number(info.urgency) : 1;

    // 1. Battery / Charging / Power (checked BEFORE settings so "Charging Settings" -> battery!)
    if (/battery|charging|charger|ac-adapter|ac adapter|unplug|power.?profile|power.?saver|upower|\btlp\b|plugged in|running on battery|full charge/.test(iconName + " " + text)) {
        if (/caution|critical|empty|low|alert|level-0|level-10|level-20|drain/.test(iconName + " " + summary + " " + body)) {
            return { glyph: "󰂃", colorRole: "red" };
        }
        if (/full.?charg|fully charged|full charge|100%|battery-full/.test(iconName + " " + summary + " " + body)) {
            if (/charging|plug/.test(iconName + " " + summary + " " + body)) {
                return { glyph: "󰂄", colorRole: "green" };
            }
            return { glyph: "󰁹", colorRole: "green" };
        }
        if (/charging|charger connected|connected to power|plugged in|ac.?online/.test(iconName + " " + app + " " + summary + " " + body)) {
            return { glyph: "󰂄", colorRole: "green" };
        }
        if (/disconnect|unplug|discharging|running on battery/.test(iconName + " " + summary + " " + body)) {
            return { glyph: "󰁿", colorRole: "peach" };
        }
        return { glyph: "󰁹", colorRole: "green" };
    }

    // 2. Power Actions (Sleep / Hibernate / Suspend / Lock / Shutdown / Reboot)
    if (/\b(hibernate|suspend|sleep)\b/.test(iconName + " " + text)) {
        return { glyph: "󰤄", colorRole: "peach" };
    }
    if (/\b(shutdown|power\s*off|reboot|restart|log\s*out|logout)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰐥", colorRole: "red" };
    }
    if (/\b(screen\s*lock|locked|lock\s*screen|idle\s*lock|hyprlock)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰌾", colorRole: "blue" };
    }

    // 3. Screenshot / Screen Recorder / Camera / OCR / Drawing
    if (/\b(screenshot|screen\s*capture|grim|slurp|satty|swappy|flameshot)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰄀", colorRole: "mauve" };
    }
    if (/media-record|\b(recorder|recording|screen\s*record|evhos\s*recorder|wf-recorder|gpu-screen-recorder)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰑊", colorRole: "red" };
    }
    if (/camera-video|video-call|\b(webcam|camera)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰕧", colorRole: "mauve" };
    }
    if (/\b(ocr|text\s*extracted|tesseract|text\s*recognition)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󱄽", colorRole: "sapphire" };
    }
    if (/\b(drawaction|drawing)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰏫", colorRole: "pink" };
    }

    // 4. Weather
    if (/weather|\b(forecast|temperature|rain|storm|humidity)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰖕", colorRole: "peach" };
    }

    // 5. Night Light / Blue Light / Caffeine / Privacy Mode
    if (/night.?light|blue.?light|hyprsunset|redshift|gammastep/.test(iconName + " " + text)) {
        return { glyph: "󰖔", colorRole: "peach" };
    }
    if (/caffeine|idle\s*inhibit|keep\s*awake|prevent\s*sleep/.test(iconName + " " + text)) {
        return { glyph: "󰅶", colorRole: "peach" };
    }
    if (/privacy\s*mode|dnd|do\s*not\s*disturb|silent\s*mode/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰈉", colorRole: "mauve" };
    }

    // 6. Theme / Wallpaper / Desktop Presets
    if (/preferences-desktop-wallpaper|\bwallpaper\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰸉", colorRole: "mauve" };
    }
    if (/preferences-desktop-theme|\b(desktop\s*presets?|theme|color\s*scheme|matugen|icon\s*pack|appearance)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰏘", colorRole: "mauve" };
    }

    // 7. System Settings / Preferences / Configuration / Hyprland
    if (/preferences-system|system-settings|\b(system\s*settings|settings|preferences|control\s*center|hypr\s*configuration|hyprland|hyprmod|configuration|config)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰒓", colorRole: "blue" };
    }

    // 8. VPN / Wi-Fi / Ethernet / Network / Airplane
    if (/network-vpn|\b(vpn|cloudflare\s*warp|warp|wireguard|tailscale|openvpn|mullvad|proton\s*vpn)\b/.test(iconName + " " + text)) {
        if (/disconnect|disabled|off|no-route|failed|error/.test(iconName + " " + summary + " " + body)) {
            return { glyph: "󰦞", colorRole: "peach" };
        }
        return { glyph: "󰦝", colorRole: "green" };
    }
    if (/airplane/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰀝", colorRole: "peach" };
    }
    if (/network-wireless|\b(wi-?fi|wireless|wlan|hotspot|ssid|iwd)\b/.test(iconName + " " + text)) {
        if (/offline|disconnect|disabled|off|no\s*internet|failed/.test(iconName + " " + summary + " " + body)) {
            return { glyph: "󰖪", colorRole: "red" };
        }
        return { glyph: "󰖩", colorRole: "sapphire" };
    }
    if (/network-wired|network-offline|network-idle|network-transmit|\b(ethernet|networkmanager|nm-applet|network|internet|lan)\b/.test(iconName + " " + app + " " + summary)) {
        if (/offline|disconnect|lost|failed/.test(iconName + " " + summary + " " + body)) {
            return { glyph: "󰖪", colorRole: "red" };
        }
        return { glyph: "󰈀", colorRole: "sapphire" };
    }

    // 9. Bluetooth / Headphones
    if (/audio-headphones|\b(headphones|headset|earbuds|airpods|buds)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰋋", colorRole: "blue" };
    }
    if (/bluetooth|\b(blueman|bluez)\b/.test(iconName + " " + text)) {
        if (/disabled|off|disconnect/.test(iconName + " " + summary + " " + body)) {
            return { glyph: "󰂲", colorRole: "subtext0" };
        }
        return { glyph: "󰂯", colorRole: "blue" };
    }

    // 10. Audio / Volume / Microphone / Music / Media
    if (/microphone|audio-input|\bmic\b/.test(iconName + " " + app + " " + summary)) {
        if (/muted|off|disabled/.test(iconName + " " + summary + " " + body)) {
            return { glyph: "󰍭", colorRole: "red" };
        }
        return { glyph: "󰍬", colorRole: "sapphire" };
    }
    if (/audio-volume|\b(volume|audio|sound|pipewire|pulseaudio|speaker|sink|easyeffects)\b/.test(iconName + " " + app + " " + summary)) {
        if (/muted|mute\b|off|0%/.test(iconName + " " + summary + " " + body)) {
            return { glyph: "󰖁", colorRole: "subtext0" };
        }
        return { glyph: "󰕾", colorRole: "sapphire" };
    }
    if (/media-playback|audio-x-generic|\b(music|media|now\s*playing|playerctl|mpris|spotify|track|song|playlist)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰎈", colorRole: "green" };
    }

    // 11. Display / Brightness / Monitor
    if (/brightness|backlight/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰃠", colorRole: "yellow" };
    }
    if (/video-display|\b(monitor|display|hdmi|screen\s*layout|resolution|refresh\s*rate)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰍹", colorRole: "blue" };
    }

    // 12. Calendar / Timer / Alarm / Focus / Wellbeing
    if (/x-office-calendar|office-calendar|\b(calendar|reminder|event|appointment|meeting|schedule)\b|^today:/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰃭", colorRole: "blue" };
    }
    if (/alarm|\b(alarm|wake\s*up)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰀠", colorRole: "peach" };
    }
    if (/timer|chronometer|\b(timer|stopwatch|pomodoro|countdown)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰔛", colorRole: "mauve" };
    }
    if (/\b(wellbeing|focus|daily\s*limit|screen\s*time|take\s*a\s*break)\b/.test(iconName + " " + text)) {
        return { glyph: "󰔟", colorRole: "peach" };
    }

    // 13. Updates / Packages
    if (/software-update|system-software-update|package-|\b(update|updater|updates|upgrade|pacman|yay|paru|flatpak|arch-update|cachy-update|package)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰚰", colorRole: "green" };
    }

    // 14. Archives / USB / Disk / Storage / Downloads / Clipboard / Files
    if (/package-x-generic|archive|\b(auto-extract|extract|extracted|unzip|zip|tar|compress|archive|file-roller)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰗄", colorRole: "peach" };
    }
    if (/drive-removable|media-flash|\b(usb|flash\s*drive|removable|eject|mounted|unmounted)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰕓", colorRole: "teal" };
    }
    if (/drive-harddisk|harddisk|\b(disk|storage|drive|btrfs|udisk|low\s*disk|space\s*low|partition)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰋊", colorRole: "teal" };
    }
    if (/\b(download|downloaded|downloading|torrent|aria2)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰇚", colorRole: "green" };
    }
    if (/\b(upload|uploaded|uploading)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰕒", colorRole: "blue" };
    }
    if (/clipboard|edit-copy|edit-paste|klipper|\b(clipboard|copied|cliphist|wl-copy|pasted)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰅌", colorRole: "sapphire" };
    }
    if (/user-trash|\b(trash|deleted|recycle)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰩺", colorRole: "subtext0" };
    }
    if (/^folder|\b(file\s*saved|folder|directory|file\s*transfer|files)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰉋", colorRole: "blue" };
    }

    // 15. Security / Auth / Polkit / Keyring / Firewall / Permissions
    if (/security-|dialog-password|\b(polkit|auth|authentication|sudo|password|keyring|kwallet|wallet|gpg|pgp|ssh|firewall|ufw|security|permission|pinentry)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰦝", colorRole: "yellow" };
    }

    // 16. Communication: Email / Phone / Chat
    if (/mail-|internet-mail|\b(mail|email|gmail|thunderbird|himalaya|inbox|new\s*email)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰇮", colorRole: "blue" };
    }
    if (/call-|\b(incoming\s*call|voice\s*call|calling|phone)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰏲", colorRole: "green" };
    }
    if (/im-|chat|\b(message|chat|dm|mention|replied|slack|discord|telegram|teams|signal|whatsapp)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰍡", colorRole: "sapphire" };
    }

    // 17. Hardware: Keyboard / Mouse / Printer / Gamepad
    if (/input-keyboard|\b(keyboard|keymap|caps\s*lock|num\s*lock|layout)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰌌", colorRole: "blue" };
    }
    if (/input-mouse|input-touchpad|\b(mouse|touchpad|trackpad)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰍽", colorRole: "blue" };
    }
    if (/printer|\b(print|printer|printing|cups)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰐪", colorRole: "blue" };
    }
    if (/input-gaming|\b(gamepad|controller|joystick|xbox|dualsense)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰊗", colorRole: "mauve" };
    }

    // 18. Developer / Git / Terminal / Cloud / Sync / Hardware Monitoring
    if (/\b(git|github|gitlab|pull\s*request|commit|merge|pipeline|ci\/cd)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰊢", colorRole: "peach" };
    }
    if (/utilities-terminal|\b(terminal|shell|bash|fish|zsh|kitty|foot|alacritty|ptyxis|build|compile|command)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰆍", colorRole: "teal" };
    }
    if (/\b(temperature|thermal|overheat|fan|cpu|gpu|memory|ram)\b/.test(iconName + " " + app + " " + summary)) {
        if (/temp|thermal|overheat|hot/.test(iconName + " " + summary)) {
            return { glyph: "󰔏", colorRole: "red" };
        }
        return { glyph: "󰍛", colorRole: "sapphire" };
    }
    if (/\b(sync|synced|syncing|backup|snapshot)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰓦", colorRole: "teal" };
    }
    if (/\b(cloud|drive|dropbox|nextcloud|onedrive|rclone)\b/.test(iconName + " " + app + " " + summary)) {
        return { glyph: "󰅟", colorRole: "sapphire" };
    }
    if (/\b(antigravity|claude|codex|chatgpt|openai|agent|assistant|ai)\b/.test(iconName + " " + app)) {
        return { glyph: "󰚩", colorRole: "mauve" };
    }

    // 19. Status: Error / Warning / Success / Info
    if (/dialog-error|\b(error|failed|failure|crash|crashed|fatal|exception|denied)\b/.test(iconName + " " + summary)) {
        return { glyph: "󰅚", colorRole: "red" };
    }
    if (/dialog-warning|\b(warning|warn|caution|attention|deprecated)\b/.test(iconName + " " + summary)) {
        return { glyph: "󰀪", colorRole: "peach" };
    }
    if (/emblem-ok|emblem-default|\b(success|succeeded|completed|finished|done|ready|connected|saved)\b/.test(iconName + " " + summary)) {
        return { glyph: "󰗠", colorRole: "green" };
    }
    if (/dialog-information/.test(iconName)) {
        return { glyph: "󰋽", colorRole: "sapphire" };
    }

    // 20. Generic System / EvhOS -> Gear icon
    if (/\b(system|evhos|systemd|daemon|service|kernel|cachyos|arch)\b/.test(app)) {
        return { glyph: "󰒓", colorRole: "blue" };
    }

    // 21. Critical urgency fallback
    if (urgency === 2) {
        return { glyph: "󰀪", colorRole: "red" };
    }

    // 22. Clean default notification bell
    return { glyph: "󰂚", colorRole: "text" };
}

function resolveColor(colorRole, themeBackend) {
    if (!themeBackend) return "#ffffff";
    if (themeBackend.liquidGlass && (colorRole === "text" || colorRole === "subtext0")) {
        return themeBackend.text;
    }
    switch (colorRole) {
        case "green":    return themeBackend.green;
        case "red":      return themeBackend.red;
        case "peach":    return themeBackend.peach;
        case "yellow":   return themeBackend.yellow;
        case "blue":     return themeBackend.blue;
        case "mauve":    return themeBackend.mauve;
        case "sapphire": return themeBackend.sapphire;
        case "teal":     return themeBackend.teal;
        case "pink":     return themeBackend.pink;
        case "subtext0": return themeBackend.subtext0;
        default:         return themeBackend.text;
    }
}

function resolveVisual(info, iconPacks, quickshell) {
    info = info || {};
    var iconHint = _str(info.icon || info.iconPath || info.appIcon);
    var appName = _str(info.appName);
    var displayName = _str(info.displayName);
    var desktopId = _str(info.desktopId);

    var isSys = isSystemCategoryApp(appName, displayName) || isGenericStatusIconName(iconHint);
    var imageSource = "";

    // Tier 1: Direct file/URL image (e.g. avatar, album art, explicit PNG/JPG/SVG path),
    // skipping dark Adwaita/GTK symbolic SVGs.
    if (iconHint && (/^(file|image|https?):\/\//.test(iconHint) || iconHint.startsWith("/"))) {
        if (!isSymbolicPath(iconHint)) {
            imageSource = _toFileUrl(iconHint);
        }
    }

    // Tier 2: Installed desktop application icon via IconPacks / checked Quickshell.iconPath,
    // skipped for system/utility/category notifications and generic freedesktop status icon names
    // so they always get crisp theme-colored semantic glyphs (gear, battery, wifi, etc.).
    if (!imageSource && !isSys) {
        var candidates = [];
        if (iconHint) candidates.push(iconHint);
        if (desktopId) candidates.push(desktopId);
        if (appName) candidates.push(appName);
        if (displayName && displayName !== appName) candidates.push(displayName);

        if (iconPacks && typeof iconPacks.resolveIcon === "function") {
            // Read iconPacks.selected to keep QML bindings reactive to icon pack switches.
            var _keepReactive = iconPacks.selected;
            for (var i = 0; i < candidates.length; i++) {
                var resolved = iconPacks.resolveIcon(candidates[i], desktopId, 64);
                if (resolved && !isSymbolicPath(resolved)) {
                    // Prefer EvhOs icon pack hits or any verified non-symbolic icon file.
                    imageSource = resolved;
                    break;
                }
            }
        }

        if (!imageSource && quickshell && typeof quickshell.iconPath === "function") {
            for (var j = 0; j < candidates.length; j++) {
                var c = candidates[j];
                if (!c || isGenericStatusIconName(c)) continue;
                var p = quickshell.iconPath(c, true) || quickshell.iconPath(c.toLowerCase(), true);
                if (p && !isSymbolicPath(p)) {
                    imageSource = _toFileUrl(p) || p;
                    break;
                }
            }
        }
    }

    // Tier 3: Semantic glyph (if a real app icon was found, derive fallback from app identity
    // alone so body text doesn't hijack it; otherwise inspect full notification text).
    var useFullText = isSys || !imageSource;
    var semantic = resolveSemanticGlyph({
        iconName: iconHint,
        appName: appName,
        displayName: displayName,
        summary: useFullText ? info.summary : "",
        body: useFullText ? info.body : "",
        urgency: info.urgency
    });

    return {
        imageSource: imageSource,
        glyph: semantic.glyph,
        colorRole: semantic.colorRole
    };
}
