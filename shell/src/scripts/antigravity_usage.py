#!/usr/bin/env python3
"""Read Google Antigravity account limits via the official `agy` CLI."""
import datetime
import json
import os
import shutil
import subprocess
import sys


CACHE_PATH = os.path.join(
    os.environ.get("XDG_RUNTIME_DIR", "/tmp"),
    "evhos",
    "antigravity-usage.json",
)


def parse_iso_timestamp(value):
    if not value:
        return None
    try:
        dt = datetime.datetime.fromisoformat(value.replace("Z", "+00:00"))
        return int(dt.timestamp())
    except Exception:
        return None


def bucket_to_window(bucket, default_mins):
    if not bucket:
        return None
    frac = bucket.get("remaining_fraction")
    if frac is None:
        return None
    used_percent = max(0.0, min(100.0, (1.0 - float(frac)) * 100.0))
    return {
        "usedPercent": round(used_percent, 2),
        "windowDurationMins": default_mins,
        "resetsAt": parse_iso_timestamp(bucket.get("reset_time")),
    }


def normalize_groups(raw_groups):
    groups = []
    for group in raw_groups or []:
        buckets = group.get("buckets") or []
        by_window = {b.get("window"): b for b in buckets}
        primary = bucket_to_window(by_window.get("5h"), 300)
        secondary = bucket_to_window(by_window.get("weekly"), 10080)
        groups.append(
            {
                "name": group.get("name") or "Models",
                "primary": primary,
                "secondary": secondary,
            }
        )
    return groups


def save_cache(payload):
    try:
        os.makedirs(os.path.dirname(CACHE_PATH), exist_ok=True)
        tmp_path = CACHE_PATH + ".tmp"
        with open(tmp_path, "w", encoding="utf-8") as fh:
            json.dump(payload, fh)
        os.replace(tmp_path, CACHE_PATH)
    except OSError:
        pass


def main():
    agy_bin = shutil.which("agy") or os.path.expanduser("~/.local/bin/agy")
    if not os.path.isfile(agy_bin):
        raise FileNotFoundError("Antigravity CLI (agy) not found — install & sign in to view live usage")

    proc = subprocess.run(
        [agy_bin, "-p", "/usage", "--output-format", "json"],
        capture_output=True,
        text=True,
        timeout=35,
    )
    stdout = (proc.stdout or "").strip()
    if proc.returncode != 0 and not stdout:
        err = (proc.stderr or "").strip().splitlines()
        raise RuntimeError(err[-1] if err else "Could not read Antigravity usage")

    data = None
    for line in reversed(stdout.splitlines()):
        line = line.strip()
        if line.startswith("{") and line.endswith("}"):
            try:
                data = json.loads(line)
                break
            except json.JSONDecodeError:
                continue
    if not isinstance(data, dict):
        raise RuntimeError("Invalid Antigravity usage response")

    cmd_data = (data.get("command") or {}).get("data") or {}
    groups = normalize_groups(cmd_data.get("groups"))
    if not groups:
        raise RuntimeError("No Antigravity quota groups returned")

    first = groups[0]
    snapshot = {
        "planType": "AI Pro",
        "primary": first.get("primary"),
        "secondary": first.get("secondary"),
        "groups": groups,
    }
    payload = {
        "snapshot": snapshot,
        "updated": datetime.datetime.now().strftime("%I:%M %p").lstrip("0"),
        "error": "",
    }
    save_cache(payload)
    print(json.dumps(payload))


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(json.dumps({"error": str(error)}))
        sys.exit(1)
