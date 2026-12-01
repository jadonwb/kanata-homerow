# Kanata Bilateral Homerow Mods

QMK/ZMK-style bilateral (hand-aware) homerow mods for
[Kanata](https://github.com/jtroo/kanata) v1.12.0+.

## What it does

Turns the home row keys (`ASDF JKL;`) into modifiers for keys on the opposite
hand, avoiding accidental modifier activation during normal typing. The alphabet
and symbol keys on the three middle rows are assigned to a hand; every other key
works with either hand's modifier. A same-hand middle-row letter or symbol
cancels an active modifier; a lone hold keeps the modifier active for the other
hand. Space is neutral.

| Key | Tap | Modifier       |
| --- | --- | -------------- |
| A   | `a` | Left GUI/Meta  |
| S   | `s` | Left Alt       |
| D   | `d` | Left Ctrl      |
| F   | `f` | Left Shift     |
| J   | `j` | Right Shift    |
| K   | `k` | Right Ctrl     |
| L   | `l` | Right Alt      |
| ;   | `;` | Right GUI/Meta |

Caps stays CapsLock. F8 permanently switches homerow mods off and on; the
`nohrm` layer passes every key through unchanged.

Behavior:

- A homerow key held for 200 ms becomes its modifier and stays active, so the
  other hand can use it for keys, mouse clicks, and key repeat.
- A same-hand non-mod middle-row letter or symbol pressed while the modifier is
  active cancels it: the modifier is released, the homerow letter is typed, then
  the pressed key is typed. For example, hold S then tap D types `sd`, not
  Alt+d.
- A same-hand homerow mod key is a tap-hold: tap it to cancel and type both
  letters, hold it to add its modifier. Hold S (Alt) and F (Shift) together for
  Alt+Shift, even when they are pressed close together; tap F instead to type
  `sf`. Three or more same-side mods stack the same way.
- The number row and every other key force the hold, so either hand's modifier
  works with them: Tab, Caps, Enter, Backspace, modifiers, function keys,
  navigation, numpad, and media keys do not cancel. Alt+Tab, Shift+Backspace,
  and Ctrl+4 work regardless of which hand holds the modifier.
- A same-hand middle-row letter or symbol pressed before the hold resolves types
  the homerow letter immediately, without waiting for the timeout.
- An opposite-hand key pressed and released before the timeout resolves the hold
  and uses the modifier. Releasing the opposite-hand key first is what keeps
  fast cross-hand rolls as plain letters.
- When a modifier is already active from one side, the opposite-hand homerow
  keys send their plain letters with that modifier. Hold S (Alt) and then hold J
  to get repeating Alt+j; J does not start a second Right Shift hold.
- Space is neutral. It types normally and does not cancel an active modifier, so
  Alt+Space and Ctrl+Space work.
- A key that is not in the cancel layer receives the modifier once the hold is
  active, even if it is on the same side. The number row and all non-typing keys
  behave this way.
- Double-tap repeat uses a 200 ms tap-repress window.
- The prior-idle guard is disabled (`tap-hold-require-prior-idle 0`). Kanata
  1.12.0 leaves a stale history entry after a layer switch, which forces the
  first homerow key after a switch to tap. A single other key press moves past
  it. The bilateral hand rule is the typing guard here.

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
graphical session. In particular, the Kanata unit does not `Want=` or `Require=`
`graphical-session.target`.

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

### Linux

```bash
cd ~/c/kanata-homerow
./install.sh
```

### Windows

Install Kanata v1.12.0+ (e.g. `kanata.exe` and `kanata-cli.exe` in
`%LOCALAPPDATA%\Programs\Kanata\`), then run:

```powershell
cd ~\c\kanata-homerow
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

This renders `homerow.kbd.template` (omitting Linux-only `defcfg` entries) to
`%USERPROFILE%\.config\kanata\homerow.kbd`, validates it with `kanata-cli.exe`,
registers the `KanataHomerow` logon Scheduled Task (launching `kanata.exe`
directly with no console window and `MultipleInstances=IgnoreNew`), and starts
Kanata.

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
4. generates `~/.config/kanata/homerow.kbd` and backs up any changed previous
   copy as `homerow.kbd.bak.YYYYMMDD-HHMMSS`,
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

The unit intentionally has no `[Install]` section.
`systemctl --user is-enabled kanata-homerow.service` should therefore report it
as `static`.

Hyprland decides _when_ Kanata starts. Systemd still owns the process after that
point and handles restart-on-failure.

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

The config uses `defhands`, `tap-hold-opposite-hand-release`, and a cancel layer
per homerow key:

```lisp
(defalias
  hrm-s (tap-hold-release-tap-keys-release 200 200 s
          (multi lalt (layer-while-held s-cancel))
          (q w e r t g z x c v b lsgt spc)  ;; same-hand non-mods: tap on press
          (a d f))                          ;; same-hand HRMs: tap on release

  cancel-s (multi @release-all-mods @release-all-cancel-layers s))

(deflayermap (s-cancel)
  q (multi @cancel-s q)              ;; non-mod key: cancel immediately
  a (tap-hold-opposite-hand-release 200
      (multi @cancel-s a)            ;; tap: cancel and type "sa"
      (multi lmet (layer-while-held a-cancel))  ;; hold: stack GUI
      (same-hand tap) (unknown-hand hold)
      (neutral-keys spc) (neutral tap)
      (timeout hold)))
```

- A same-hand non-mod letter or symbol is in the tap-on-press list, so it taps
  the homerow key immediately. Space is in that list too.
- A same-hand homerow mod key is in the tap-on-press-then-release list: a tap
  resolves as tap when it is released, while holding it lets both keys time out
  into modifiers and stack.
- `concurrent-tap-hold yes` makes each homerow key's timeout start when it is
  pressed, so S+F pressed together stack instead of waiting for S first.
- Every other key holds on press and release, or on the hold timeout. This
  covers the number row, Tab, Caps, Enter, Backspace, modifiers, function keys,
  navigation, and numpad, so either hand's modifier works with them.
- The hold action also activates a per-key cancel layer. On that layer, a
  same-hand non-mod letter or symbol runs `cancel-X` immediately: release the
  modifiers and cancel layers, tap the homerow letter, then tap the pressed key.
- A same-hand homerow mod key is a tap-hold on that layer: tap cancels and types
  both letters, hold adds its modifier and activates its own cancel layer.
- The opposite-hand homerow keys are mapped to their plain letters on each
  cancel layer. An active modifier therefore composes with them and they repeat
  normally instead of starting a second hold.
- The cancel action releases all cancel layers, so later keys in the same hold
  are normal instead of repeating the homerow letter.
- `(neutral-keys spc)` with `(neutral tap)` keeps Space from activating a
  modifier while a homerow key is still undecided. Space does not cancel an
  active modifier.

`tap-hold-opposite-hand-release` waits for the interrupting key's release so
fast cross-hand rolls stay letters. Plain `tap-hold-opposite-hand` would
activate the modifier on the opposite key's press and can misfire during rolls.

## Bilateral hand map

The `defhands` block in `homerow.kbd.template` lists only the alphabet and
symbol keys on the three middle rows. The split follows standard US QWERTY touch
typing:

| Left hand                   | Right hand            |
| --------------------------- | --------------------- |
| Q W E R T                   | Y U I O P `[` `]` `\` |
| A S D F G                   | H J K L `;` `'`       |
| Z X C V B, `lsgt` (ISO key) | N M `,` `.` `/`       |

Every key outside this list is outside the same-hand tap lists, so it holds on
press and release or on the hold timeout. That is why the number row, Tab,
Caps, Enter, Backspace, modifiers, function keys, navigation, numpad, and media
keys work with either hand's modifier. Space is neutral.

Each homerow key also has a matching `*-cancel` layer that mirrors this
middle-row split. If you add a letter or symbol key to `defhands` and want it to
cancel, add it to the relevant `*-cancel` layers too.

If you use a different physical layout, keep the map aligned with the hand that
actually presses each key. The map is physical: Kanata applies it before any
layout remapping.

See the
[Kanata configuration guide](https://github.com/jtroo/kanata/blob/main/docs/config.adoc)
for the full syntax reference.
