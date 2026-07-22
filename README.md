# Kanata Bilateral Homerow Mods

QMK-style bilateral (hand-aware) homerow mods for
[Kanata](https://github.com/jtroo/kanata) v1.12.0+.

## What it does

Turns your home row keys (ASDF JKL;) into modifiers while held, using
hand-awareness to prevent accidental modifier activation during fast typing:

- **Same-hand rolls** → always tap (no accidental mods)
- **Opposite-hand chords** → modifier activates (PermissiveHold)
- **Fast typing guard** → taps immediately if you're typing quickly
- **Double-tap repeat** → works within 150ms window

## Modifier layout (GACS order)

| Key  | Tap      | Hold                              |
| ---- | -------- | --------------------------------- |
| A    | a        | Left GUI/Meta                     |
| S    | s        | Left Alt                          |
| D    | d        | Left Ctrl                         |
| F    | f        | Left Shift                        |
| J    | j        | Right Shift                       |
| K    | k        | Right Ctrl                        |
| L    | l        | Right Alt                         |
| ;    | ;        | Right GUI/Meta                    |
| Caps | CapsLock | Disable homerow mods (while held) |

## Prerequisites

**⚠️ Permissions must be set up correctly.** Kanata needs access to `/dev/input`
and `/dev/uinput`. If permissions are misconfigured, the kanata service may
continually attempt to grab keyboard input and fail to release it while the
system attempts to startu — potentially leaving your keyboard and system
unresponsive until a reboot. The `install.sh` script checks and offers to fix
permissions automatically.

(This is from personal experience on my omarchy laptop, which does autologin,
may not occur on systems with greeters and login screens.)

You must be in the `input` and `uinput` groups and have a udev rule for
`/dev/uinput`. See
[Kanata's setup guide](https://github.com/jtroo/kanata/blob/main/docs/setup-linux.md)
for details.

## Install

```bash
cd ~/c/kanata-homerow
./install.sh --enable
```

You'll need to be in the `input` and `uinput` groups (the script handles this).
You will have to logout and log back in for the group changes to take place.

## Startup options

Pick one. All approaches use the same systemd service for crash recovery
(`Restart=on-failure`).

### Option A: Omarchy (Hyprland with helpers)

Install **without** enabling autostart:

```bash
./install.sh
```

Add to `~/.config/hypr/autostart.lua`:

```lua
-- Start kanata via systemd when Hyprland launches
o.exec_on_start("systemctl --user start kanata-homerow.service")
```

Uses `o.exec_on_start()` (not `o.launch_on_start()`) because kanata runs as a
background service, not a GUI app — `uwsm-app` scoping isn't needed here.

### Option B: Raw Hyprland Lua (no Omarchy)

Install **without** enabling autostart:

```bash
./install.sh
```

Add to your Hyprland Lua config:

```lua
hl.on("hyprland.start", function()
  hl.exec_cmd("systemctl --user start kanata-homerow.service")
end)
```

> Hyprland 0.55+ uses Lua. The old `exec-once =` in `hyprland.conf` is
> deprecated.

### Option C: Systemd only (Ubuntu, GNOME, any Linux)

Works on any systemd-based distro — no compositor required:

```bash
./install.sh --enable
```

Manage:

```bash
systemctl --user status  kanata-homerow.service
systemctl --user restart kanata-homerow.service
systemctl --user stop    kanata-homerow.service
systemctl --user disable kanata-homerow.service
```

### Why compositor-triggered is safer

When started by Hyprland (options A/B), kanata only runs after the graphical
session is fully up. If it fails during startup, it won't interfere with system
initialization of input. This shoud not be technically necessary, just extra
paranoid.

## Requirements

- [Kanata](https://github.com/jtroo/kanata) v1.12.0+
- Linux with uinput (`sudo modprobe uinput`)
- User in `input` and `uinput` groups

## How it works

Uses `tap-hold-keys` with same-hand keys in `tap-on-press` for bilateral safety.
Unlisted keys use PermissiveHold — the hold decision is deferred until the
interrupting key is released. Combined with `tap-hold-require-prior-idle` to
prevent misfires during fast typing.

See the
[Kanata config guide](https://github.com/jtroo/kanata/blob/main/docs/config.adoc)
for details.
