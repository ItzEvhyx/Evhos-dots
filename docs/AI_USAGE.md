# AI Usage Viewer

EvhOS includes a built-in AI quota monitor (`CodexUsageDashboard.qml`) inside the top Calendar & Weather popup, supporting three tabs:

- **Codex** — queries OpenAI Codex rate limits via `~/.config/evhos/codex-usage/usage.py` (`codex app-server --listen stdio://`)
- **Claude** — reads Claude model quota groups via `~/.local/share/evhos/src/scripts/antigravity_usage.py` (`agy -p /usage --output-format json`)
- **Antigravity** — reads Gemini / Antigravity model quota groups via the same `agy` CLI endpoint and caches results in `$XDG_RUNTIME_DIR/evhos/antigravity-usage.json`

## Enabling Live Usage

EvhOS does **not** force-install proprietary AI CLIs during setup. The widget works automatically as soon as you install and sign in to whichever CLI you use:

- **For Codex**: Install the OpenAI Codex CLI (`codex`) and sign in (`codex login`).
- **For Antigravity & Claude**: Install the Google Antigravity CLI (`agy`) and sign in.

If either CLI is not installed or not signed in, the viewer displays a clean setup hint without affecting the rest of the shell.
