# Kanata Bilateral Homerow Mods

QMK-style bilateral (hand-aware) homerow mods for
[Kanata](https://github.com/jtroo/kanata) v1.12.0+.

## What it does

Turns the home row keys (`ASDF JKL;`) into modifiers while held while using
hand-awareness to avoid accidental modifier activation during normal typing.

| Key | Tap | Hold |
| --- | --- | --- |
| A | `a` | Left GUI/Meta |
| S | `s` | Left Alt |
| D | `d` | Left Ctrl |
| F | `f` | Left Shift |
| J | `j` | Right Shift |
| K | `k` | Right Ctrl |
| L | `l` | Right Alt |
| ; | `;` | Right GUI/Meta |
| Caps | CapsLock | Temporarily disable homerow mods |

Behavior:

- Same-hand rolls resolve as taps.
- Opposite-hand chords can activate the modifier.
- A 150 ms prior-idle guard reduces modifier misfires while typing quickly.
- Double-tap repeat uses a 150 ms tap-repress window.

## Startup design

Kanata runs as a **systemd user service**, but the service is intentionally not
enabled under `default.target`.

Hyprland starts it after the graphical session is running:

```text
UWSM / Hyprland startup
        ↓
Hyprland Lua autostart
        ↓
systemctl --user start kanata-homerow.service
        ↓
systemd supervises Kanata
```

This keeps Kanata out of the dependency graph that starts and stops the
graphical session. In particular, the Kanata unit does not `Want=` or
`Require=` `graphical-session.target`.

If Kanata crashes after startup, `Restart=on-failure` lets systemd restart
Kanata without involving Hyprland or UWSM.

## Requirements

Kanata needs access to both Linux input subsystems:

- read/grab access to `/dev/input/event*`
- write access to `/dev/uinput`

The user therefore needs membership in the `input` and `uinput` groups. The
installer checks this and can configure the `uinput` group, kernel module, and
udev rule.

After changing group membership, **log out and back in** before expecting the
service to work.

## Install

```bash
cd ~/c/kanata-homerow
./install.sh
```

By default, Kanata uses its own keyboard-only device detection rather than
hard-coding whichever keyboard happened to exist during installation.

To deliberately restrict Kanata to one device:

```bash
./install.sh --device /dev/input/by-path/platform-i8042-serio-0-event-kbd
```

The installer:

1. checks Kanata and the templates,
2. checks/fixes `input` and `uinput` access,
3. ensures the `uinput` module and udev rule are present,
4. generates `~/.config/kanata/homerow.kbd`,
5. installs `~/.config/systemd/user/kanata-homerow.service`,
6. removes old systemd enablement left by previous versions,
7. validates the generated Kanata configuration,
8. starts the service immediately when the current login already has the
   required permissions.

## Hyprland autostart

Add this to `~/.config/hypr/autostart.lua`:

```lua
o.exec_on_start("systemctl --user start kanata-homerow.service")
```

Do **not** run:

```bash
systemctl --user enable kanata-homerow.service
```

The unit intentionally has no `[Install]` section. `systemctl --user
is-enabled kanata-homerow.service` should therefore report it as `static`.

Hyprland decides *when* Kanata starts. Systemd still owns the process after
that point and handles restart-on-failure.

## Device startup behavior

The generated Kanata config uses:

```lisp
linux-continue-if-no-devs-found yes
linux-device-detect-mode keyboard-only
```

This prevents a temporary lack of input devices during session startup from
being treated as a fatal configuration failure, and keeps automatic detection
focused on keyboard devices.

When `--device` is used, the installer also generates an explicit `linux-dev`
entry for that device.

## Service management

```bash
systemctl --user status kanata-homerow.service
systemctl --user restart kanata-homerow.service
systemctl --user stop kanata-homerow.service
journalctl --user -u kanata-homerow.service -b
```

For a live log while reproducing a failure:

```bash
journalctl --user -fu kanata-homerow.service
```

## Permission diagnostics

Check the current login's groups:

```bash
id
```

Check the virtual output device:

```bash
ls -l /dev/uinput
test -w /dev/uinput && echo writable || echo NOT-WRITABLE
```

Check whether the current login can read input devices:

```bash
for dev in /dev/input/event*; do
  printf '%-20s ' "$dev"
  test -r "$dev" && echo readable || echo NOT-READABLE
done
```

If the installer just added `input` or `uinput`, log out and back in before
debugging further.

## How the homerow behavior works

The config uses `tap-hold-keys` with same-hand keys in `tap-on-press`.
Same-hand rolls therefore resolve immediately as taps. Unlisted keys use the
PermissiveHold behavior, so opposite-hand chords can resolve the homerow key as
a modifier.

See the
[Kanata configuration guide](https://github.com/jtroo/kanata/blob/main/docs/config.adoc)
for the full syntax reference.
