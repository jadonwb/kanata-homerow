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
if [[ ! -c "$UINPUT" ]]; then
    echo ""
    echo "WARNING: $UINPUT not found. The uinput kernel module may not be loaded."
    echo "  Try: sudo modprobe uinput"
    echo ""
    read -rp "Load uinput module now? (requires sudo) [y/N]: " load_uinput
    if [[ "$load_uinput" =~ ^[Yy]$ ]]; then
        sudo modprobe uinput
        echo "→ uinput module loaded."
    fi
elif [[ "$(stat -c '%G' "$UINPUT" 2>/dev/null)" != "uinput" ]]; then
    echo ""
    echo "WARNING: $UINPUT has wrong group: $(stat -c '%G' "$UINPUT")"
    echo "Kanata needs $UINPUT to belong to the uinput group."
    echo ""
    echo "Create a udev rule to fix this:"
    echo ""
    echo "  echo 'KERNEL==\"uinput\", MODE=\"0660\", GROUP=\"uinput\", OPTIONS+=\"static_node=uinput\"' \\"
    echo "    | sudo tee /etc/udev/rules.d/99-input.rules > /dev/null"
    echo "  sudo udevadm control --reload-rules && sudo udevadm trigger"
    echo ""
    read -rp "Create udev rule now? (requires sudo) [y/N]: " fix_udev
    if [[ "$fix_udev" =~ ^[Yy]$ ]]; then
        echo 'KERNEL=="uinput", MODE="0660", GROUP="uinput", OPTIONS+="static_node=uinput"' \
            | sudo tee /etc/udev/rules.d/99-input.rules > /dev/null
        sudo udevadm control --reload-rules
        sudo udevadm trigger
        sudo modprobe -r uinput 2>/dev/null || true
        sudo modprobe uinput
        echo "→ Udev rule created and uinput reinitialized."
    else
        echo "  Skipping — you'll need to fix this manually before kanata will work."
    fi
else
    echo "→ /dev/uinput permissions are correct."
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
    echo "→ Enabling and starting kanata-homerow.service..."
    systemctl --user enable --now kanata-homerow.service
    echo ""
    systemctl --user status kanata-homerow.service --no-pager || true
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
