#!/bin/bash
# install.sh — One-command setup for Kanata Bilateral Homerow Mods
# Repo: ~/c/kanata-homerow
# Based on official setup: https://github.com/jtroo/kanata/blob/main/docs/setup-linux.md
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/kanata"
CONFIG_FILE="$CONFIG_DIR/homerow.kbd"
SERVICE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
SERVICE_FILE="$SERVICE_DIR/kanata-homerow.service"
TEMPLATE="$SCRIPT_DIR/homerow.kbd.template"
SERVICE_TEMPLATE="$SCRIPT_DIR/kanata-homerow.service"

ENABLE=false
DEVICE=""

usage() {
    cat <<EOF
Usage: $0 [OPTIONS]

One-command setup for Kanata Bilateral Homerow Mods.

Options:
  --device <path>   Use a specific keyboard device (default: auto-detect all)
  --enable          Enable and start the systemd service after install
  -h, --help        Show this help

Examples:
  $0                          # Auto-detect keyboard, install config + service
  $0 --enable                 # Auto-detect + enable autostart
  $0 --device /dev/input/by-path/platform-i8042-serio-0-event-kbd
  $0 --device /dev/input/by-path/platform-i8042-serio-0-event-kbd --enable

After install, manage the service with:
  systemctl --user status  kanata-homerow.service
  systemctl --user restart kanata-homerow.service
  systemctl --user stop    kanata-homerow.service
  systemctl --user disable kanata-homerow.service
EOF
}

# ── Parse args ──────────────────────────────────────────
while [[ $# -gt 0 ]]; do
    case "$1" in
        --device)
            if [[ $# -lt 2 || -z "$2" ]]; then
                echo "ERROR: --device requires a path argument"
                exit 1
            fi
            DEVICE="$2"
            shift 2
            ;;
        --enable)
            ENABLE=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            usage
            exit 1
            ;;
    esac
done

# ── Detect keyboard device ──────────────────────────────
if [[ -z "$DEVICE" ]]; then
    shopt -s nullglob
    devices=(/dev/input/by-path/*-kbd)
    shopt -u nullglob

    if [[ ${#devices[@]} -eq 0 ]]; then
        echo "→ No *-kbd devices found — kanata will auto-detect all keyboards."
    elif [[ ${#devices[@]} -eq 1 ]]; then
        DEVICE="${devices[0]}"
        echo "→ Auto-detected keyboard: $DEVICE"
    else
        echo "Multiple keyboard devices found. Choose one (or press Enter to auto-detect all):"
        echo ""
        for i in "${!devices[@]}"; do
            printf "  %d) %s\n" "$((i+1))" "${devices[$i]}"
        done
        echo ""
        read -rp "Enter number (1-${#devices[@]}) or Enter to skip: " choice
        if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#devices[@]} )); then
            DEVICE="${devices[$((choice-1))]}"
        else
            echo "→ Using kanata auto-detection for all keyboards."
            DEVICE=""
        fi
    fi
fi

# Validate device if one was chosen
if [[ -n "$DEVICE" ]]; then
    if [[ ! -e "$DEVICE" ]]; then
        echo "ERROR: Device not found: $DEVICE"
        exit 1
    fi
    echo "→ Keyboard device: $DEVICE"
    DEVICE_LINE="linux-dev ($DEVICE)"
else
    DEVICE_LINE=";; linux-dev not set — kanata will auto-detect all keyboards"
fi

# ── Pre-flight checks ───────────────────────────────────
for f in "$TEMPLATE" "$SERVICE_TEMPLATE"; do
    if [[ ! -f "$f" ]]; then
        echo "ERROR: Missing template file: $f"
        echo "Make sure you're running install.sh from the repo directory."
        exit 1
    fi
done

if ! command -v kanata &>/dev/null; then
    echo "WARNING: kanata not found in PATH. Install it first:"
    echo "  https://github.com/jtroo/kanata#pre-built-executables"
fi

# ── Check groups ────────────────────────────────────────
MISSING_GROUPS=()
GROUPS_CHANGED=false
if ! groups | grep -qw input; then
    MISSING_GROUPS+=("input")
fi
if ! getent group uinput &>/dev/null; then
    MISSING_GROUPS+=("uinput (group doesn't exist)")
elif ! groups | grep -qw uinput; then
    MISSING_GROUPS+=("uinput")
fi

if [[ ${#MISSING_GROUPS[@]} -gt 0 ]]; then
    echo ""
    echo "⚠️  Missing required group memberships:"
    for g in "${MISSING_GROUPS[@]}"; do
        echo "   - $g"
    done
    echo ""
    echo "Kanata needs access to /dev/input and /dev/uinput."
    echo ""
    read -rp "Fix group memberships now? (requires sudo) [y/N]: " fix_groups
    if [[ "$fix_groups" =~ ^[Yy]$ ]]; then
        sudo groupadd --system uinput 2>/dev/null || true
        sudo usermod -aG input "$USER"
        sudo usermod -aG uinput "$USER"
        GROUPS_CHANGED=true
        echo "→ Added $USER to input and uinput groups."
        echo "  You must log out and back in for this to take effect."
    else
        echo "  Skipping — kanata may fail to start until groups are fixed."
    fi
else
    echo "→ User is in input and uinput groups."
fi

# ── Check /dev/uinput permissions ───────────────────────
UINPUT="/dev/uinput"
UDEV_RULE='KERNEL=="uinput", MODE="0660", GROUP="uinput", OPTIONS+="static_node=uinput"'
UDEV_RULE_FILE="/etc/udev/rules.d/99-input.rules"
MODULES_LOAD_FILE="/etc/modules-load.d/uinput.conf"

uinput_ok=false
if [[ -w "$UINPUT" ]] && [[ -f "$MODULES_LOAD_FILE" ]] && grep -qx 'uinput' "$MODULES_LOAD_FILE"; then
    uinput_ok=true
fi

if $uinput_ok; then
    echo "→ /dev/uinput is writable and the uinput module is persisted at boot."
else
    echo ""
    if [[ ! -c "$UINPUT" ]]; then
        echo "⚠️  $UINPUT not found — the uinput kernel module is not loaded."
    else
        echo "⚠️  $UINPUT is not writable by $USER (mode/group: $(stat -c '%a %G' "$UINPUT"))."
    fi
    if [[ ! -f "$MODULES_LOAD_FILE" ]] || ! grep -qx 'uinput' "$MODULES_LOAD_FILE"; then
        echo "⚠️  uinput is not configured to load at boot."
    fi
    echo "Kanata needs write access to $UINPUT to inject key events."
    echo ""
    echo "This fix will:"
    echo "  1. Install the udev rule:  $UDEV_RULE_FILE"
    echo "  2. Persist module load:     $MODULES_LOAD_FILE"
    echo "  3. Reload udev and load the uinput module now"
    echo ""
    read -rp "Apply the uinput fix now? (requires sudo) [y/N]: " fix_uinput
    if [[ "$fix_uinput" =~ ^[Yy]$ ]]; then
        echo "$UDEV_RULE" | sudo tee "$UDEV_RULE_FILE" > /dev/null
        echo 'uinput' | sudo tee "$MODULES_LOAD_FILE" > /dev/null
        sudo udevadm control --reload-rules || true
        sudo udevadm trigger || true
        sudo modprobe -r uinput 2>/dev/null || true
        sudo modprobe uinput || true
        echo "→ udev rule installed, module persisted, uinput loaded."
        if [[ ! -w "$UINPUT" ]]; then
            echo "  Still not writable — log out and back in for group changes to apply."
        fi
    else
        echo "  Skipping — you'll need to fix this manually before kanata will work."
    fi
fi

# ── Create directories ──────────────────────────────────
mkdir -p "$CONFIG_DIR" "$SERVICE_DIR"

# ── Generate kbd config from template ───────────────────
echo ""
echo "→ Writing config: $CONFIG_FILE"
sed "s|;; {{DEVICE}}|$DEVICE_LINE|g" "$TEMPLATE" > "$CONFIG_FILE"
echo "  Done."

# ── Install systemd service ─────────────────────────────
echo "→ Installing service: $SERVICE_FILE"
sed "s|{{CONFIG_PATH}}|$CONFIG_FILE|g" "$SERVICE_TEMPLATE" > "$SERVICE_FILE"
echo "  Done."

# ── Reload systemd ──────────────────────────────────────
echo "→ Reloading systemd user daemon..."
systemctl --user daemon-reload

# ── Enable if requested ─────────────────────────────────
if $ENABLE; then
    systemctl --user enable kanata-homerow.service
    if $GROUPS_CHANGED || [[ ! -w "$UINPUT" ]]; then
        echo "→ Service enabled (starts on next login)."
        echo "  Not starting now — kanata can't access $UINPUT in this session."
        if $GROUPS_CHANGED; then
            echo "  Log out and back in for the group changes to take effect."
        else
            echo "  Fix the /dev/uinput permissions, then run:"
            echo "    systemctl --user start kanata-homerow.service"
        fi
    else
        systemctl --user start kanata-homerow.service
        echo "→ Service enabled and started."
        echo ""
        systemctl --user status kanata-homerow.service --no-pager || true
    fi
else
    echo ""
    echo "Service installed but not enabled."
    echo "To enable autostart: systemctl --user enable --now kanata-homerow.service"
fi

echo ""
echo "═══ Install complete ═══"
echo "Config:  $CONFIG_FILE"
echo "Service: $SERVICE_FILE"
if [[ -n "$DEVICE" ]]; then
    echo "Device:  $DEVICE"
else
    echo "Device:  auto-detect (all keyboards)"
fi
echo ""
