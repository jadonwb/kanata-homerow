#!/usr/bin/env bash
# install.sh — setup for Kanata Bilateral Homerow Mods
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/kanata"
CONFIG_FILE="$CONFIG_DIR/homerow.kbd"
SERVICE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
SERVICE_FILE="$SERVICE_DIR/kanata-homerow.service"
CONFIG_TEMPLATE="$SCRIPT_DIR/homerow.kbd.template"
SERVICE_TEMPLATE="$SCRIPT_DIR/kanata-homerow.service"

DEVICE=""

usage() {
    cat <<EOF
Usage: $0 [OPTIONS]

Install Kanata bilateral homerow mods as a systemd user service.

The service is intentionally NOT enabled with systemd. Hyprland should start it
from Lua after the graphical session is running.

Options:
  --device <path>   Restrict Kanata to one input device.
                    Default: Kanata keyboard-only auto-detection.
  -h, --help        Show this help.

Examples:
  $0
  $0 --device /dev/input/by-path/platform-i8042-serio-0-event-kbd

Hyprland/Omarchy autostart:
  o.exec_on_start("systemctl --user start kanata-homerow.service")
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --device)
            if [[ $# -lt 2 || -z "$2" ]]; then
                echo "ERROR: --device requires a path argument" >&2
                exit 1
            fi
            DEVICE="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "ERROR: unknown option: $1" >&2
            usage
            exit 1
            ;;
    esac
done

for file in "$CONFIG_TEMPLATE" "$SERVICE_TEMPLATE"; do
    if [[ ! -f "$file" ]]; then
        echo "ERROR: missing template: $file" >&2
        exit 1
    fi
done

if ! KANATA_PATH="$(command -v kanata)"; then
    echo "ERROR: kanata was not found in PATH." >&2
    echo "Install Kanata first, then run this script again." >&2
    exit 1
fi

if [[ -n "$DEVICE" && ! -e "$DEVICE" ]]; then
    echo "ERROR: input device does not exist: $DEVICE" >&2
    exit 1
fi

echo "→ Kanata: $KANATA_PATH"
if [[ -n "$DEVICE" ]]; then
    echo "→ Input:  $DEVICE"
else
    echo "→ Input:  keyboard-only auto-detection"
fi

# ── Permissions ──────────────────────────────────────────

if ! getent group input >/dev/null; then
    echo "ERROR: the 'input' group does not exist on this system." >&2
    exit 1
fi

if ! getent group uinput >/dev/null; then
    echo ""
    read -rp "Create the required system group 'uinput'? (requires sudo) [Y/n]: " answer
    if [[ ! "$answer" =~ ^[Nn]$ ]]; then
        sudo groupadd --system uinput
    else
        echo "ERROR: Kanata requires access to /dev/uinput." >&2
        exit 1
    fi
fi

GROUPS_CHANGED=false
MISSING_GROUPS=()

if ! id -nG "$USER" | tr ' ' '\n' | grep -qx input; then
    MISSING_GROUPS+=(input)
fi

if ! id -nG "$USER" | tr ' ' '\n' | grep -qx uinput; then
    MISSING_GROUPS+=(uinput)
fi

if ((${#MISSING_GROUPS[@]})); then
    echo ""
    echo "Missing group membership: ${MISSING_GROUPS[*]}"
    read -rp "Add $USER to the missing groups? (requires sudo) [Y/n]: " answer
    if [[ ! "$answer" =~ ^[Nn]$ ]]; then
        for group in "${MISSING_GROUPS[@]}"; do
            sudo usermod -aG "$group" "$USER"
        done
        GROUPS_CHANGED=true
        echo "→ Group membership updated."
        echo "  Log out and back in before Kanata can use the new groups."
    else
        echo "WARNING: Kanata may not be able to access input devices."
    fi
else
    echo "→ User is configured for input and uinput groups."
fi

UDEV_RULE_FILE="/etc/udev/rules.d/99-input.rules"
MODULES_LOAD_FILE="/etc/modules-load.d/uinput.conf"
UDEV_RULE='KERNEL=="uinput", MODE="0660", GROUP="uinput", OPTIONS+="static_node=uinput"'

need_uinput_setup=false

if [[ ! -f "$MODULES_LOAD_FILE" ]] || ! grep -qx 'uinput' "$MODULES_LOAD_FILE"; then
    need_uinput_setup=true
fi

if [[ ! -f "$UDEV_RULE_FILE" ]] || ! grep -Fqx "$UDEV_RULE" "$UDEV_RULE_FILE"; then
    need_uinput_setup=true
fi

if [[ ! -c /dev/uinput ]]; then
    need_uinput_setup=true
fi

if $need_uinput_setup; then
    echo ""
    echo "Kanata needs the uinput module and a udev rule for /dev/uinput."
    read -rp "Install/fix the uinput setup? (requires sudo) [Y/n]: " answer
    if [[ ! "$answer" =~ ^[Nn]$ ]]; then
        printf '%s\n' "$UDEV_RULE" | sudo tee "$UDEV_RULE_FILE" >/dev/null
        printf '%s\n' 'uinput' | sudo tee "$MODULES_LOAD_FILE" >/dev/null
        sudo udevadm control --reload-rules
        sudo modprobe uinput
        sudo udevadm trigger --subsystem-match=misc --action=add 2>/dev/null || sudo udevadm trigger
        echo "→ uinput setup installed."
    else
        echo "WARNING: Kanata may not be able to create its virtual input device."
    fi
else
    echo "→ uinput module/rule setup looks good."
fi

# ── Install config and service ───────────────────────────

mkdir -p "$CONFIG_DIR" "$SERVICE_DIR"

if [[ -n "$DEVICE" ]]; then
    DEVICE_CONFIG="linux-dev ($DEVICE)"
else
    DEVICE_CONFIG=";; linux-dev omitted: use keyboard-only auto-detection"
fi

config="$(<"$CONFIG_TEMPLATE")"
config="${config//\{\{DEVICE_CONFIG\}\}/$DEVICE_CONFIG}"

# Keep the previous generated config when its content changes, so a local tweak
# is never lost silently.
if [[ -f "$CONFIG_FILE" ]] && ! cmp -s <(printf '%s\n' "$config") "$CONFIG_FILE"; then
    backup="$CONFIG_FILE.bak.$(date +%Y%m%d-%H%M%S)"
    cp -- "$CONFIG_FILE" "$backup"
    echo "→ Backup: $backup"
fi

printf '%s\n' "$config" >"$CONFIG_FILE"

service="$(<"$SERVICE_TEMPLATE")"
service="${service//\{\{KANATA_PATH\}\}/$KANATA_PATH}"
service="${service//\{\{CONFIG_PATH\}\}/$CONFIG_FILE}"

# Remove any enablement left behind by older versions of this setup before
# replacing the unit with the new static, Hyprland-triggered service.
systemctl --user stop kanata-homerow.service 2>/dev/null || true
systemctl --user disable kanata-homerow.service 2>/dev/null || true

printf '%s\n' "$service" >"$SERVICE_FILE"

systemctl --user daemon-reload
systemctl --user reset-failed kanata-homerow.service 2>/dev/null || true

echo "→ Config:  $CONFIG_FILE"
echo "→ Service: $SERVICE_FILE"

if "$KANATA_PATH" --cfg "$CONFIG_FILE" --check >/dev/null; then
    echo "→ Kanata configuration check passed."
else
    echo "ERROR: Kanata rejected the generated configuration." >&2
    "$KANATA_PATH" --cfg "$CONFIG_FILE" --check
    exit 1
fi

# ── Current-session checks/start ─────────────────────────

CURRENT_GROUPS="$(id -nG)"
CURRENT_PERMISSIONS=true

for group in input uinput; do
    if ! tr ' ' '\n' <<<"$CURRENT_GROUPS" | grep -qx "$group"; then
        CURRENT_PERMISSIONS=false
    fi
done

if [[ ! -w /dev/uinput ]]; then
    CURRENT_PERMISSIONS=false
fi

readable_input=false
shopt -s nullglob
for dev in /dev/input/event*; do
    if [[ -r "$dev" ]]; then
        readable_input=true
        break
    fi
done
shopt -u nullglob

if ! $readable_input; then
    CURRENT_PERMISSIONS=false
fi

echo ""
if $GROUPS_CHANGED || ! $CURRENT_PERMISSIONS; then
    echo "Installed successfully, but Kanata was not started in this login session."
    echo "Log out and back in so the input/uinput group permissions take effect."
else
    if systemctl --user start kanata-homerow.service; then
        echo "→ Kanata is running for the current session."
    else
        echo "ERROR: Kanata failed to start." >&2
        echo "Inspect the failure with:" >&2
        echo "  journalctl --user -u kanata-homerow.service -b -n 100 --no-pager" >&2
        exit 1
    fi
fi

cat <<'EOF'

Hyprland startup
-----------------
Add this to ~/.config/hypr/autostart.lua:

  o.exec_on_start("systemctl --user start kanata-homerow.service")

The unit is intentionally static and is not enabled under default.target.
Hyprland owns when it starts; systemd owns supervision/restart after that.

Useful commands:
  systemctl --user status kanata-homerow.service
  systemctl --user restart kanata-homerow.service
  systemctl --user stop kanata-homerow.service
  journalctl --user -u kanata-homerow.service -b
EOF
