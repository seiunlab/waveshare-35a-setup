#!/usr/bin/env bash
# ==============================================================================
# Waveshare 3.5inch RPi LCD (A) — All-in-One Automated Setup Script
# Reference: https://www.waveshare.com/wiki/3.5inch_RPi_LCD_(A)
# Repository: https://github.com/seiunlab/waveshare-35a-setup/tree/main
#
# Supports:
#   - Raspberry Pi OS Trixie & Bookworm (Desktop: Pi 4 / Pi 5)
#   - Raspberry Pi OS Trixie & Bookworm (Lite & Desktop: Zero 2 W / Pi 3 / All Pi)
#     * Auto-handles Trixie modular packages (rpd-x-core / rpd-theme / rpd-preferences)
#       and Bookworm legacy package (raspberrypi-ui-mods)
#     * Installs xserver-xorg-video-fbdev + xserver-xorg-legacy + Xwrapper.config
#     * Explicit /etc/X11/xorg.conf.d/99-fbdev.conf + boot-time SPI fb auto-sync
#   - Raspberry Pi OS Bullseye 64-bit (FBCP build + rc.local)
#   - Raspberry Pi OS Bullseye 32-bit & Buster (waveshare/LCD-show)
#   - Touch calibration (evdev + xinput-calibrator + 99-calibration.conf)
#   - Screen rotation (0 / 90 / 180 / 270 degrees with synced touch matrix)
#   - Optional Camera coexistence mode (vc4-kms-v3d + 98-spi-screen.conf)
#   - Optional Virtual Keyboard (matchbox-keyboard + toggle script + panel icon)
#   - Safe backup & full --uninstall restoration
# ==============================================================================

set -euo pipefail

SCRIPT_VERSION="1.2.1"
MARKER_BEGIN="# >>> waveshare35a-auto-setup >>>"
MARKER_END="# <<< waveshare35a-auto-setup <<<"
DISABLED_TAG="# [waveshare35a-disabled] "
BACKUP_BASE="/var/backups/waveshare35a-setup"
WAVESHARE_DTBO_URL="https://files.waveshare.com/wiki/common/Waveshare35a.zip"
WAVESHARE_FBCP_URL="https://files.waveshare.com/wiki/common/Rpi-fbcp.zip"
WAVESHARE_LCDSHOW_REPO="https://github.com/waveshare/LCD-show.git"

# Default CLI options
MODE="auto"
ROTATE="0"
ENABLE_CAMERA=0
ENABLE_KEYBOARD=0
INSTALL_BROWSER=0
SKIP_UPGRADE=0
NO_REBOOT=0
DO_UNINSTALL=0
DO_FIX_ADS7846=0
DRY_RUN=0
TARGET_USER=""
TEMP_DIRS=()

cleanup_temp_dirs() {
    local d
    if [[ ${#TEMP_DIRS[@]} -gt 0 ]]; then
        for d in "${TEMP_DIRS[@]}"; do
            [[ -n "$d" && -d "$d" ]] && rm -rf "$d"
        done
    fi
}
trap cleanup_temp_dirs EXIT

# ------------------------------------------------------------------------------
# Logging Helpers
# ------------------------------------------------------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

log_info()  { echo -e "${CYAN}[INFO]${NC} $*"; }
log_ok()    { echo -e "${GREEN}[OK]${NC} $*"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_err()   { echo -e "${RED}[ERROR]${NC} $*" >&2; }

usage() {
    cat <<'EOF'
Waveshare 3.5inch RPi LCD (A) Automated Setup Script

Usage:
  sudo bash setup-waveshare35a.sh [OPTIONS]

  # One-liner from GitHub:
  curl -fsSL https://raw.githubusercontent.com/seiunlab/waveshare-35a-setup/main/setup-waveshare35a.sh | sudo bash
  curl -fsSL https://raw.githubusercontent.com/seiunlab/waveshare-35a-setup/main/setup-waveshare35a.sh | sudo bash -s -- --rotate 180 --keyboard

Options:
  --mode <mode>       Setup mode (default: auto)
                        auto             Auto-detect OS, arch, Pi model, and Desktop/Lite
                        bookworm-desktop Trixie/Bookworm Desktop (Wiki 3.1.1: Pi 4 & Pi 5 / Desktop)
                        bookworm-lite    Trixie/Bookworm Lite    (Wiki 3.1.2: All Pi models)
                        bullseye-64      Bullseye 64-bit FBCP    (Wiki 3.2)
                        legacy-lcdshow   Bullseye 32-bit/Buster  (Wiki 3.3: LCD-show)
  --rotate <deg>      Screen orientation: 0, 90, 180, or 270 (default: 0)
  --camera            Enable camera coexistence config on Bookworm/Trixie (Wiki 3.1.1 Step 5)
  --keyboard          Install & configure matchbox-keyboard virtual keyboard (Wiki 3.5)
  --with-browser      Install Chromium browser in bookworm-lite mode (Wiki 3.1.2 optional)
  --user <username>   Target login user for .bash_profile / autologin (default: auto-detected)
  --skip-upgrade      Skip 'apt upgrade / full-upgrade' in bookworm-lite mode (faster setup)
  --no-reboot         Do not automatically reboot after setup completes
  --fix-ads7846       Remove dtoverlay=ads7846 from config.txt (Wiki 3.3.1 apt-upgrade fix)
  --uninstall         Restore backed-up config files and remove waveshare35a settings
  --dry-run           Show detected environment and planned actions without modifying files
  -h, --help          Show this help message
EOF
}

# ------------------------------------------------------------------------------
# Argument Parsing
# ------------------------------------------------------------------------------
parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --mode)
                [[ $# -lt 2 ]] && { log_err "--mode requires an argument."; exit 1; }
                MODE="$2"; shift 2 ;;
            --rotate)
                [[ $# -lt 2 ]] && { log_err "--rotate requires an argument."; exit 1; }
                ROTATE="$2"; shift 2 ;;
            --user)
                [[ $# -lt 2 ]] && { log_err "--user requires an argument."; exit 1; }
                TARGET_USER="$2"; shift 2 ;;
            --camera)       ENABLE_CAMERA=1; shift ;;
            --keyboard)     ENABLE_KEYBOARD=1; shift ;;
            --with-browser) INSTALL_BROWSER=1; shift ;;
            --skip-upgrade) SKIP_UPGRADE=1; shift ;;
            --no-reboot)    NO_REBOOT=1; shift ;;
            --fix-ads7846)  DO_FIX_ADS7846=1; shift ;;
            --uninstall)    DO_UNINSTALL=1; shift ;;
            --dry-run)      DRY_RUN=1; shift ;;
            -h|--help)      usage; exit 0 ;;
            *)
                log_err "Unknown option: $1"
                usage
                exit 1 ;;
        esac
    done

    case "$MODE" in
        auto|bookworm-desktop|bookworm-lite|bullseye-64|legacy-lcdshow) ;;
        *) log_err "Invalid --mode: $MODE"; exit 1 ;;
    esac

    case "$ROTATE" in
        0|90|180|270) ;;
        *) log_err "Invalid --rotate: $ROTATE (must be 0, 90, 180, or 270)"; exit 1 ;;
    esac
}

# ------------------------------------------------------------------------------
# Environment Detection
# ------------------------------------------------------------------------------
detect_environment() {
    OS_CODENAME="unknown"
    OS_PRETTY="unknown"
    if [[ -r /etc/os-release ]]; then
        # shellcheck disable=SC1091
        source /etc/os-release
        OS_CODENAME="${VERSION_CODENAME:-unknown}"
        OS_PRETTY="${PRETTY_NAME:-unknown}"
    fi

    ARCH="$(dpkg --print-architecture 2>/dev/null || uname -m)"

    PI_MODEL="Unknown"
    if [[ -r /proc/device-tree/model ]]; then
        PI_MODEL="$(tr -d '\0' < /proc/device-tree/model)"
    fi

    MEM_TOTAL_KB=0
    if [[ -r /proc/meminfo ]]; then
        MEM_TOTAL_KB="$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo || echo 0)"
    fi

    IS_PI4_OR_5=0
    if [[ "$PI_MODEL" =~ Raspberry\ Pi\ (4|5|400|500|Compute\ Module\ (4|5)) ]]; then
        IS_PI4_OR_5=1
    fi

    # Determine boot & config.txt paths
    if [[ -f /boot/firmware/config.txt ]]; then
        BOOT_DIR="/boot/firmware"
    elif [[ -f /boot/config.txt ]]; then
        BOOT_DIR="/boot"
    else
        BOOT_DIR="/boot/firmware"
        log_warn "config.txt not found in /boot/firmware or /boot; defaulting to $BOOT_DIR"
    fi
    CONFIG_TXT="${BOOT_DIR}/config.txt"

    # Determine overlays directories (copy to all valid locations)
    OVERLAY_DIRS=()
    [[ -d /boot/firmware/overlays ]] && OVERLAY_DIRS+=("/boot/firmware/overlays")
    if [[ -d /boot/overlays ]]; then
        if [[ ! -d /boot/firmware/overlays ]] || [[ "$(readlink -f /boot/overlays)" != "$(readlink -f /boot/firmware/overlays)" ]]; then
            OVERLAY_DIRS+=("/boot/overlays")
        fi
    fi
    if [[ ${#OVERLAY_DIRS[@]} -eq 0 ]]; then
        OVERLAY_DIRS+=("${BOOT_DIR}/overlays")
    fi

    # Detect Desktop vs Lite (check actual desktop metapackages/sessions, not bare xinit)
    IS_DESKTOP=0
    if dpkg -l raspberrypi-ui-mods 2>/dev/null | grep -q '^ii' || \
       dpkg -l rpd-x-core 2>/dev/null | grep -q '^ii' || \
       dpkg -l rpd-wayland-core 2>/dev/null | grep -q '^ii' || \
       dpkg -l lxsession 2>/dev/null | grep -q '^ii' || \
       dpkg -l labwc 2>/dev/null | grep -q '^ii' || \
       dpkg -l wayfire 2>/dev/null | grep -q '^ii'; then
        IS_DESKTOP=1
    fi

    # Determine target non-root user
    if [[ -z "$TARGET_USER" ]]; then
        if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
            TARGET_USER="${SUDO_USER}"
        elif id -u pi >/dev/null 2>&1; then
            TARGET_USER="pi"
        else
            TARGET_USER="$(awk -F: '$3 >= 1000 && $3 < 65534 {print $1; exit}' /etc/passwd || true)"
        fi
    fi

    if [[ -n "$TARGET_USER" ]] && id -u "$TARGET_USER" >/dev/null 2>&1; then
        TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
    else
        TARGET_USER="root"
        TARGET_HOME="/root"
        log_warn "No non-root user detected; falling back to root."
    fi

    # Resolve --mode auto
    RESOLVED_MODE="$MODE"
    if [[ "$MODE" == "auto" ]]; then
        case "$OS_CODENAME" in
            trixie|bookworm)
                if [[ $IS_DESKTOP -eq 1 ]]; then
                    RESOLVED_MODE="bookworm-desktop"
                else
                    RESOLVED_MODE="bookworm-lite"
                fi
                ;;
            bullseye)
                if [[ "$ARCH" == "arm64" || "$ARCH" == "aarch64" ]]; then
                    RESOLVED_MODE="bullseye-64"
                else
                    RESOLVED_MODE="legacy-lcdshow"
                fi
                ;;
            buster|stretch)
                RESOLVED_MODE="legacy-lcdshow"
                ;;
            *)
                log_warn "Unrecognized OS codename '${OS_CODENAME}'. Defaulting to bookworm-desktop."
                RESOLVED_MODE="bookworm-desktop"
                ;;
        esac
    fi
}

print_summary() {
    echo "======================================================================"
    echo " Waveshare 3.5inch RPi LCD (A) Automated Setup (v${SCRIPT_VERSION})"
    echo "======================================================================"
    echo " OS             : ${OS_PRETTY} (${OS_CODENAME})"
    echo " Architecture   : ${ARCH}"
    echo " Pi Model       : ${PI_MODEL} (RAM: $((MEM_TOTAL_KB / 1024)) MB)"
    echo " Desktop Found  : $([[ $IS_DESKTOP -eq 1 ]] && echo 'Yes' || echo 'No (Lite)')"
    echo " Boot Config    : ${CONFIG_TXT}"
    echo " Overlay Dir(s) : ${OVERLAY_DIRS[*]}"
    echo " Target User    : ${TARGET_USER} (${TARGET_HOME})"
    echo " Selected Mode  : ${RESOLVED_MODE}"
    echo " Rotation       : ${ROTATE} deg"
    echo " Camera Mode    : $([[ $ENABLE_CAMERA -eq 1 ]] && echo 'Enabled' || echo 'Disabled')"
    echo " Virtual Kbd    : $([[ $ENABLE_KEYBOARD -eq 1 ]] && echo 'Enabled' || echo 'Disabled')"
    echo "======================================================================"
}

# ------------------------------------------------------------------------------
# Backup & File Manipulation Helpers
# ------------------------------------------------------------------------------
init_backup_dir() {
    BACKUP_DIR="${BACKUP_BASE}/$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$BACKUP_DIR"
    ln -sfn "$BACKUP_DIR" "${BACKUP_BASE}/latest"
    log_info "Backup directory created: ${BACKUP_DIR}"
}

backup_file() {
    local src="$1"
    if [[ -f "$src" ]]; then
        local dst="${BACKUP_DIR}${src}"
        if [[ ! -f "$dst" ]]; then
            mkdir -p "$(dirname "$dst")"
            cp -a "$src" "$dst"
        fi
    fi
}

strip_managed_block() {
    local file="$1"
    [[ -f "$file" ]] || return 0
    local tmp
    tmp="$(mktemp)"
    awk -v start="$MARKER_BEGIN" -v end="$MARKER_END" '
        $0 == start { skip=1; next }
        $0 == end   { skip=0; next }
        !skip       { print }
    ' "$file" > "$tmp"
    cat "$tmp" > "$file"
    rm -f "$tmp"
}

comment_out_config_pattern() {
    local file="$1"
    local regex="$2"
    [[ -f "$file" ]] || return 0
    local tmp
    tmp="$(mktemp)"
    awk -v re="$regex" -v tag="$DISABLED_TAG" '
        $0 ~ re && $0 !~ /^[[:space:]]*#/ { print tag $0; next }
        { print }
    ' "$file" > "$tmp"
    cat "$tmp" > "$file"
    rm -f "$tmp"
}

restore_commented_config_lines() {
    local file="$1"
    [[ -f "$file" ]] || return 0
    local tmp
    tmp="$(mktemp)"
    awk -v tag="$DISABLED_TAG" '
        index($0, tag) == 1 { print substr($0, length(tag) + 1); next }
        { print }
    ' "$file" > "$tmp"
    cat "$tmp" > "$file"
    rm -f "$tmp"
}

detect_spi_fb_device() {
    local fb name
    for fb in /sys/class/graphics/fb*; do
        [[ -r "${fb}/name" ]] || continue
        name="$(cat "${fb}/name" 2>/dev/null || true)"
        if [[ "$name" =~ (ili9486|fbtft|waveshare) ]]; then
            echo "/dev/$(basename "$fb")"
            return 0
        fi
    done
    if [[ -e /dev/fb1 ]]; then
        echo "/dev/fb1"
    else
        # Before first reboot on non-KMS config, hdmi_force_hotplug=1 creates fb0 (HDMI) and SPI becomes fb1
        echo "/dev/fb1"
    fi
}

# ------------------------------------------------------------------------------
# Rotation Mapping (Display Overlay + ADS7846 Touch Calibration)
# ------------------------------------------------------------------------------
get_overlay_line() {
    case "$ROTATE" in
        0)   echo "dtoverlay=waveshare35a" ;;
        90)  echo "dtoverlay=waveshare35a:rotate=180" ;;
        180) echo "dtoverlay=waveshare35a:rotate=270" ;;
        270) echo "dtoverlay=waveshare35a:rotate=0" ;;
    esac
}

get_screen_resolution() {
    case "$ROTATE" in
        90|270) echo "320 480" ;;
        *)      echo "480 320" ;;
    esac
}

get_touch_calibration() {
    # Returns "CALIB_STRING|SWAP_AXES"
    # Base (0 deg / landscape): Wiki exact values "3932 300 294 3801", SwapAxes=1
    case "$ROTATE" in
        0)   echo "3932 300 294 3801|1" ;;
        90)  echo "3932 300 3801 294|0" ;;
        180) echo "300 3932 3801 294|1" ;;
        270) echo "300 3932 294 3801|0" ;;
    esac
}

# ------------------------------------------------------------------------------
# Shared Installation Steps
# ------------------------------------------------------------------------------
install_waveshare35a_dtbo() {
    log_info "Installing waveshare35a.dtbo..."
    apt-get update -qq
    apt-get install -y unzip wget cmake

    local workdir
    workdir="$(mktemp -d)"
    TEMP_DIRS+=("$workdir")

    wget -q --show-progress -O "${workdir}/Waveshare35a.zip" "$WAVESHARE_DTBO_URL"
    unzip -qo "${workdir}/Waveshare35a.zip" -d "$workdir"

    local dtbo_file
    dtbo_file="$(find "$workdir" -maxdepth 3 -name 'waveshare35a.dtbo' | head -n 1 || true)"
    if [[ -z "$dtbo_file" ]]; then
        log_err "waveshare35a.dtbo not found inside Waveshare35a.zip!"
        exit 1
    fi

    for dir in "${OVERLAY_DIRS[@]}"; do
        mkdir -p "$dir"
        cp -f "$dtbo_file" "${dir}/waveshare35a.dtbo"
        log_ok "Copied waveshare35a.dtbo -> ${dir}/"
    done
}

configure_boot_config() {
    local cvt_res="$1"       # e.g., "480 320"
    local include_mode1="$2" # 1 = include hdmi_mode=1, 0 = omit
    local enable_kms="$3"    # 1 = keep/add vc4-kms-v3d (camera mode), 0 = disable vc4-kms-v3d

    log_info "Configuring ${CONFIG_TXT}..."
    backup_file "$CONFIG_TXT"
    strip_managed_block "$CONFIG_TXT"

    if [[ "$enable_kms" -eq 0 ]]; then
        # Disable KMS/FKMS and display_auto_detect so SPI fbdev does not conflict with DRM
        comment_out_config_pattern "$CONFIG_TXT" '^[[:space:]]*dtoverlay=vc4-f?kms-v3d'
        comment_out_config_pattern "$CONFIG_TXT" '^[[:space:]]*display_auto_detect=1'
    else
        restore_commented_config_lines "$CONFIG_TXT"
    fi

    local overlay_line
    overlay_line="$(get_overlay_line)"

    {
        echo ""
        echo "$MARKER_BEGIN"
        echo "[all]"
        if [[ "$enable_kms" -eq 0 ]]; then
            if [[ $IS_PI4_OR_5 -eq 0 ]]; then
                # Pi Zero 2 W (512MB RAM) -> gpu_mem=32, Pi 3 (1GB) -> gpu_mem=64
                if [[ $MEM_TOTAL_KB -gt 0 && $MEM_TOTAL_KB -le 600000 ]]; then
                    echo "gpu_mem=32"
                else
                    echo "gpu_mem=64"
                fi
            fi
            echo "display_auto_detect=0"
            echo "disable_fw_kms_setup=1"
            echo "max_framebuffers=2"
        fi
        echo "dtparam=spi=on"
        echo "${overlay_line}"
        echo "hdmi_force_hotplug=1"
        if [[ ! "$PI_MODEL" =~ Zero ]]; then
            echo "max_usb_current=1"
        fi
        echo "hdmi_group=2"
        if [[ "$include_mode1" -eq 1 ]]; then
            echo "hdmi_mode=1"
        fi
        echo "hdmi_mode=87"
        echo "hdmi_cvt ${cvt_res} 60 6 0 0 0"
        echo "hdmi_drive=2"
        echo "display_rotate=0"
        if [[ "$enable_kms" -eq 1 ]]; then
            echo "dtoverlay=vc4-kms-v3d"
            echo "max_framebuffers=2"
        fi
        echo "$MARKER_END"
    } >> "$CONFIG_TXT"

    log_ok "Updated ${CONFIG_TXT} (${overlay_line}, hdmi_cvt=${cvt_res}, camera=${enable_kms})"
}

configure_touchscreen() {
    log_info "Configuring resistive touchscreen (evdev + xinput-calibrator)..."
    apt-get update -qq
    apt-get install -y xserver-xorg-input-evdev xinput-calibrator

    mkdir -p /usr/share/X11/xorg.conf.d
    if [[ -f /usr/share/X11/xorg.conf.d/10-evdev.conf ]]; then
        cp -rf /usr/share/X11/xorg.conf.d/10-evdev.conf /usr/share/X11/xorg.conf.d/45-evdev.conf
    else
        log_warn "/usr/share/X11/xorg.conf.d/10-evdev.conf not found; evdev may use default rules."
    fi

    local calib_pair calib_vals swap_axes
    calib_pair="$(get_touch_calibration)"
    calib_vals="${calib_pair%%|*}"
    swap_axes="${calib_pair##*|}"

    local calib_conf="/usr/share/X11/xorg.conf.d/99-calibration.conf"
    backup_file "$calib_conf"
    cat > "$calib_conf" <<EOF
${MARKER_BEGIN}
Section "InputClass"
    Identifier "calibration"
    MatchProduct "ADS7846 Touchscreen"
    Option "Calibration" "${calib_vals}"
    Option "SwapAxes" "${swap_axes}"
    Option "EmulateThirdButton" "1"
    Option "EmulateThirdButtonTimeout" "1000"
    Option "EmulateThirdButtonMoveThreshold" "300"
EndSection
${MARKER_END}
EOF
    log_ok "Wrote ${calib_conf} (Calibration=\"${calib_vals}\", SwapAxes=\"${swap_axes}\")"
}

install_fb_sync_service() {
    local fbdev_conf="/etc/X11/xorg.conf.d/99-fbdev.conf"
    local helper="/usr/local/sbin/waveshare35a-fb-sync.sh"
    local unit="/etc/systemd/system/waveshare35a-fb-sync.service"

    cat > "$helper" <<'EOF'
#!/usr/bin/env bash
# Automatically align /etc/X11/xorg.conf.d/99-fbdev.conf with the SPI LCD framebuffer (/dev/fb0 or /dev/fb1)
set -euo pipefail

CONF="/etc/X11/xorg.conf.d/99-fbdev.conf"
[[ -f "$CONF" ]] || exit 0

TARGET_FB=""
for fb in /sys/class/graphics/fb*; do
    [[ -r "${fb}/name" ]] || continue
    name="$(cat "${fb}/name" 2>/dev/null || true)"
    if [[ "$name" =~ (ili9486|fbtft|waveshare) ]]; then
        TARGET_FB="/dev/$(basename "$fb")"
        break
    fi
done

if [[ -z "$TARGET_FB" ]]; then
    if [[ -e /dev/fb1 ]]; then
        TARGET_FB="/dev/fb1"
    elif [[ -e /dev/fb0 ]]; then
        TARGET_FB="/dev/fb0"
    else
        exit 0
    fi
fi

sed -i "s|Option \"fbdev\" \"/dev/fb[0-9]\+\"|Option \"fbdev\" \"${TARGET_FB}\"|g" "$CONF"
EOF
    chmod 755 "$helper"

    cat > "$unit" <<EOF
[Unit]
Description=Sync Waveshare 3.5inch SPI LCD Framebuffer Path for Xorg
After=systemd-udev-settle.service local-fs.target
Before=getty@tty1.service

[Service]
Type=oneshot
ExecStart=${helper}

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload || true
    systemctl enable waveshare35a-fb-sync.service 2>/dev/null || true
    log_ok "Installed boot-time SPI framebuffer sync service (waveshare35a-fb-sync.service)"
}

fix_duplicate_polkit_agent() {
    # Prevent "GDBus.Error:org.freedesktop.PolicyKit1.Error.Failed:
    # An authentication agent already exists for the given subject"
    # On Trixie/Bookworm Lite + rpd-x-core + startx, lxsession starts an auth agent
    # while /etc/xdg/autostart/lxpolkit.desktop also launches lxpolkit, causing a duplicate.
    if [[ -f /etc/xdg/autostart/lxpolkit.desktop ]]; then
        local autostart_dir="${TARGET_HOME}/.config/autostart"
        local override_file="${autostart_dir}/lxpolkit.desktop"
        mkdir -p "$autostart_dir"
        backup_file "$override_file"
        cat > "$override_file" <<EOF
${MARKER_BEGIN}
[Desktop Entry]
Type=Application
Name=LXPolKit
Hidden=true
${MARKER_END}
EOF
        chown -R "${TARGET_USER}:${TARGET_USER}" "${TARGET_HOME}/.config"
        log_ok "Prevented duplicate lxpolkit autostart via ${override_file}"
    fi
}

configure_bookworm_x11_autostart() {
    log_info "Configuring X11 fbdev driver, permissions, and auto-start for user '${TARGET_USER}'..."

    # 1. Install fbdev driver + xserver-xorg-legacy (REQUIRED on Trixie/Bookworm when KMS is disabled!)
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y xserver-xorg-video-fbdev xserver-xorg-legacy

    # 2. Configure /etc/X11/Xwrapper.config (NO leading spaces!)
    # Without needs_root_rights=yes, startx fails with "Cannot open /dev/tty0 (Permission denied)" when KMS is off.
    local xwrapper="/etc/X11/Xwrapper.config"
    mkdir -p /etc/X11
    backup_file "$xwrapper"
    cat > "$xwrapper" <<'EOF'
allowed_users=anybody
needs_root_rights=yes
EOF
    log_ok "Configured ${xwrapper} (needs_root_rights=yes)"

    # Ensure target user belongs to tty and video groups
    if [[ "$TARGET_USER" != "root" ]]; then
        usermod -aG tty,video "$TARGET_USER" 2>/dev/null || true
    fi

    # 3. Disable conflicting X11 configs (20-noglamor.conf & 99-fbturbo.conf)
    if [[ -f /usr/share/X11/xorg.conf.d/20-noglamor.conf ]]; then
        backup_file /usr/share/X11/xorg.conf.d/20-noglamor.conf
        mv -f /usr/share/X11/xorg.conf.d/20-noglamor.conf /usr/share/X11/xorg.conf.d/20-noglamor.conf.bak
        log_ok "Disabled conflicting 20-noglamor.conf"
    fi
    if [[ -f /usr/share/X11/xorg.conf.d/99-fbturbo.conf ]]; then
        backup_file /usr/share/X11/xorg.conf.d/99-fbturbo.conf
        mv -f /usr/share/X11/xorg.conf.d/99-fbturbo.conf /usr/share/X11/xorg.conf.d/99-fbturbo.conf.bak
        log_ok "Disabled conflicting 99-fbturbo.conf"
    fi

    # 4. Write explicit X11 fbdev configuration
    mkdir -p /etc/X11/xorg.conf.d
    if [[ $ENABLE_CAMERA -eq 1 ]]; then
        rm -f /etc/X11/xorg.conf.d/99-fbdev.conf
        local spi_conf="/etc/X11/xorg.conf.d/98-spi-screen.conf"
        backup_file "$spi_conf"
        cat > "$spi_conf" <<EOF
${MARKER_BEGIN}
Section "Device"
    Identifier "SPI Screen"
    Driver "fbdev"
    Option "fbdev" "/dev/fb0"
    Option "ShadowFB" "on"
EndSection
${MARKER_END}
EOF
        log_ok "Wrote camera coexistence config: ${spi_conf}"
    else
        rm -f /etc/X11/xorg.conf.d/98-spi-screen.conf
        local spi_fb res_pair res_w res_h
        spi_fb="$(detect_spi_fb_device)"
        res_pair="$(get_screen_resolution)"
        res_w="${res_pair%% *}"
        res_h="${res_pair##* }"

        local fbdev_conf="/etc/X11/xorg.conf.d/99-fbdev.conf"
        backup_file "$fbdev_conf"
        cat > "$fbdev_conf" <<EOF
${MARKER_BEGIN}
Section "ServerLayout"
    Identifier "SPI Layout"
    Screen "SPI Screen"
EndSection

Section "Device"
    Identifier "SPI Display"
    Driver "fbdev"
    Option "fbdev" "${spi_fb}"
    Option "ShadowFB" "on"
EndSection

Section "Monitor"
    Identifier "SPI Monitor"
EndSection

Section "Screen"
    Identifier "SPI Screen"
    Monitor "SPI Monitor"
    Device "SPI Display"
    DefaultDepth 16
    SubSection "Display"
        Depth 16
        Modes "${res_w}x${res_h}"
        Virtual ${res_w} ${res_h}
    EndSubSection
EndSection
${MARKER_END}
EOF
        log_ok "Wrote ${fbdev_conf} (fbdev=${spi_fb}, ${res_w}x${res_h}, 16-bit ShadowFB)"
        install_fb_sync_service
    fi

    # 5. ~/.bash_profile (guarded so SSH logins never hang trying to run startx!)
    local bash_profile="${TARGET_HOME}/.bash_profile"
    touch "$bash_profile"
    backup_file "$bash_profile"
    strip_managed_block "$bash_profile"

    cat >> "$bash_profile" <<EOF

${MARKER_BEGIN}
# Auto-start Xorg on Waveshare 3.5" SPI LCD (only on local tty1; avoids SSH delay)
if [ -z "\${SSH_CONNECTION:-}" ] && [ -z "\${DISPLAY:-}" ] && [ "\$(tty 2>/dev/null)" = "/dev/tty1" ]; then
    SPI_FB=""
    for fb in /sys/class/graphics/fb*; do
        if [ -r "\${fb}/name" ] && grep -qiE 'ili9486|fbtft|waveshare' "\${fb}/name" 2>/dev/null; then
            SPI_FB="/dev/\$(basename "\$fb")"
            break
        fi
    done
    if [ -n "\$SPI_FB" ]; then
        export FRAMEBUFFER="\$SPI_FB"
    elif [ -e /dev/fb1 ]; then
        export FRAMEBUFFER=/dev/fb1
    else
        export FRAMEBUFFER=/dev/fb0
    fi
    startx > /tmp/xorg_start.log 2> /tmp/xorg_errors
fi
${MARKER_END}
EOF
    chown "${TARGET_USER}:${TARGET_USER}" "$bash_profile"
    log_ok "Updated ${bash_profile}"

    # 6. Disable LightDM if installed (we use CLI autologin + startx on tty1)
    if systemctl list-unit-files lightdm.service 2>/dev/null | grep -q lightdm.service; then
        systemctl disable lightdm.service 2>/dev/null || true
        log_ok "Disabled lightdm.service (using tty1 autologin + startx)"
    fi

    # 7. CLI auto-login & switch Wayland -> X11 (raspi-config)
    if command -v raspi-config >/dev/null 2>&1; then
        log_info "Setting CLI auto-login (B2) and X11 backend (W1) via raspi-config..."
        raspi-config nonint do_boot_behaviour B2 || log_warn "raspi-config do_boot_behaviour B2 returned non-zero"
        raspi-config nonint do_wayland W1 2>/dev/null || log_warn "raspi-config do_wayland W1 not supported on this OS; continuing."
    else
        log_warn "raspi-config not found; skipping automated B2/W1 switch."
    fi

    # Ensure getty@tty1 autologin targets the detected user even if not 'pi'
    if [[ "$TARGET_USER" != "root" ]]; then
        local getty_dropin="/etc/systemd/system/getty@tty1.service.d/autologin.conf"
        if [[ -f "$getty_dropin" ]]; then
            backup_file "$getty_dropin"
            sed -i "s/--autologin [^ ]*/--autologin ${TARGET_USER}/g" "$getty_dropin"
            systemctl daemon-reload || true
            log_ok "Verified tty1 autologin user is '${TARGET_USER}'"
        fi
    fi

    # 8. Prevent duplicate PolicyKit authentication agent popup on X11 startup
    fix_duplicate_polkit_agent
}

install_virtual_keyboard() {
    log_info "Installing virtual keyboard (matchbox-keyboard) [Wiki 3.5]..."
    apt-get update -qq
    apt-get install -y matchbox-keyboard

    local toggle_script="/usr/bin/toggle-matchbox-keyboard.sh"
    cat > "$toggle_script" <<'EOF'
#!/bin/bash
# Toggle matchbox-keyboard virtual keyboard
PID="$(pidof matchbox-keyboard || true)"
if [ -n "$PID" ]; then
    killall matchbox-keyboard
else
    matchbox-keyboard &
fi
EOF
    chmod +x "$toggle_script"

    mkdir -p /usr/local/share/applications
    local desktop_file="/usr/local/share/applications/toggle-matchbox-keyboard.desktop"
    cat > "$desktop_file" <<'EOF'
[Desktop Entry]
Name=Toggle Matchbox Keyboard
Comment=Toggle Matchbox Keyboard
Exec=toggle-matchbox-keyboard.sh
Type=Application
Icon=matchbox-keyboard.png
Categories=Panel;Utility;MB
EOF

    local panel_candidates=(
        "${TARGET_HOME}/.config/lxpanel/LXDE-pi/panels/panel"
        "/etc/xdg/lxpanel/LXDE-pi/panels/panel"
    )
    local injected=0
    for pfile in "${panel_candidates[@]}"; do
        if [[ -f "$pfile" ]]; then
            backup_file "$pfile"
            if ! grep -q "toggle-matchbox-keyboard.desktop" "$pfile"; then
                if grep -q "type=launchbar" "$pfile"; then
                    awk '
                        /type=launchbar/ { in_lb=1 }
                        in_lb && /Config[[:space:]]*\{/ {
                            print
                            print "    Button {"
                            print "      id=/usr/local/share/applications/toggle-matchbox-keyboard.desktop"
                            print "    }"
                            in_lb=0
                            next
                        }
                        { print }
                    ' "$pfile" > "${pfile}.tmp" && mv "${pfile}.tmp" "$pfile"
                    [[ "$pfile" == "${TARGET_HOME}"* ]] && chown "${TARGET_USER}:${TARGET_USER}" "$pfile"
                    log_ok "Added virtual keyboard button to ${pfile}"
                    injected=1
                    break
                fi
            else
                log_info "Virtual keyboard button already present in ${pfile}"
                injected=1
                break
            fi
        fi
    done

    if [[ $injected -eq 0 ]]; then
        log_warn "LXPanel config not yet initialized (normal before first desktop login). Desktop entry is ready at ${desktop_file}."
    fi
}

# ------------------------------------------------------------------------------
# Mode-Specific Workflows
# ------------------------------------------------------------------------------
run_bookworm_desktop() {
    log_info "Running Mode: Trixie / Bookworm Desktop (Wiki 3.1.1)"
    install_waveshare35a_dtbo
    configure_boot_config "480 320" 1 "$ENABLE_CAMERA"
    configure_bookworm_x11_autostart
    configure_touchscreen
}

run_bookworm_lite() {
    log_info "Running Mode: Trixie / Bookworm Lite — All Pi Versions (Wiki 3.1.2)"
    apt-get update
    if [[ $SKIP_UPGRADE -eq 0 ]]; then
        DEBIAN_FRONTEND=noninteractive apt-get upgrade -y
        DEBIAN_FRONTEND=noninteractive apt-get full-upgrade -y
    else
        log_info "Skipping apt upgrade/full-upgrade (--skip-upgrade)."
    fi

    log_info "Installing minimal Xorg + fbdev + legacy wrapper..."
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends xserver-xorg xinit
    DEBIAN_FRONTEND=noninteractive apt-get install -y xserver-xorg-video-fbdev xserver-xorg-legacy

    # Bookworm uses 'raspberrypi-ui-mods'; Trixie replaced it with modular 'rpd-x-core' metapackages
    local ui_mods_candidate
    ui_mods_candidate="$(apt-cache policy raspberrypi-ui-mods 2>/dev/null | awk '/Candidate:/ {print $2}' || true)"

    if [[ -n "$ui_mods_candidate" && "$ui_mods_candidate" != "(none)" ]]; then
        log_info "Installing LightDM + Raspberry Pi UI (Bookworm: raspberrypi-ui-mods)..."
        DEBIAN_FRONTEND=noninteractive apt-get install -y lightdm raspberrypi-ui-mods
    else
        log_info "Installing Raspberry Pi X11 Desktop (Trixie: rpd-x-core + rpd-theme + rpd-preferences)..."
        DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends rpd-x-core
        DEBIAN_FRONTEND=noninteractive apt-get install -y rpd-theme rpd-preferences || \
            log_warn "Optional rpd-theme / rpd-preferences skipped; continuing with rpd-x-core."
    fi

    if [[ $INSTALL_BROWSER -eq 1 ]]; then
        log_info "Installing Chromium browser..."
        DEBIAN_FRONTEND=noninteractive apt-get install -y chromium || \
        DEBIAN_FRONTEND=noninteractive apt-get install -y chromium-browser || \
        log_warn "Could not install chromium/chromium-browser."
    fi

    install_waveshare35a_dtbo
    configure_boot_config "480 320" 1 "$ENABLE_CAMERA"
    configure_bookworm_x11_autostart
    configure_touchscreen
}

run_bullseye_64() {
    log_info "Running Mode: Bullseye 64-bit with FBCP (Wiki 3.2)"
    install_waveshare35a_dtbo
    configure_boot_config "480 320" 1 0
    configure_touchscreen

    log_info "Building and installing rpi-fbcp..."
    apt-get install -y cmake build-essential unzip wget libraspberrypi-dev || \
    apt-get install -y cmake build-essential unzip wget

    local workdir
    workdir="$(mktemp -d)"
    TEMP_DIRS+=("$workdir")

    wget -q --show-progress -O "${workdir}/Rpi-fbcp.zip" "$WAVESHARE_FBCP_URL"
    unzip -qo "${workdir}/Rpi-fbcp.zip" -d "$workdir"

    local fbcp_src
    fbcp_src="$(find "$workdir" -maxdepth 2 -type d -iname '*fbcp*' | head -n 1 || true)"
    if [[ -z "$fbcp_src" ]]; then
        log_err "Could not locate rpi-fbcp source directory."
        exit 1
    fi

    mkdir -p "${fbcp_src}/build"
    (
        cd "${fbcp_src}/build"
        cmake ..
        make -j"$(nproc)"
        install -m 755 fbcp /usr/local/bin/fbcp
    )
    log_ok "Installed /usr/local/bin/fbcp"

    local rc_local="/etc/rc.local"
    if [[ ! -f "$rc_local" ]]; then
        cat > "$rc_local" <<'EOF'
#!/bin/sh -e
exit 0
EOF
        chmod +x "$rc_local"
    fi
    backup_file "$rc_local"
    strip_managed_block "$rc_local"

    local tmp
    tmp="$(mktemp)"
    awk -v begin="$MARKER_BEGIN" -v end="$MARKER_END" '
        /^[[:space:]]*exit 0/ && !inserted {
            print begin
            print "sleep 7"
            print "/usr/local/bin/fbcp &"
            print end
            inserted=1
        }
        { print }
        END {
            if (!inserted) {
                print begin
                print "sleep 7"
                print "/usr/local/bin/fbcp &"
                print end
                print "exit 0"
            }
        }
    ' "$rc_local" > "$tmp"
    cat "$tmp" > "$rc_local"
    chmod +x "$rc_local"
    rm -f "$tmp"
    log_ok "Configured fbcp auto-start in ${rc_local}"
}

run_legacy_lcdshow() {
    log_info "Running Mode: Bullseye 32-bit / Buster via waveshare/LCD-show (Wiki 3.3)"
    apt-get update -qq
    apt-get install -y git

    local repo_dir="/opt/waveshare-LCD-show"
    if [[ -d "${repo_dir}/.git" ]]; then
        git -C "$repo_dir" pull --ff-only || true
    else
        rm -rf "$repo_dir"
        git clone --depth 1 "$WAVESHARE_LCDSHOW_REPO" "$repo_dir"
    fi

    chmod +x "${repo_dir}/LCD35-show"
    backup_file "$CONFIG_TXT"

    local args=()
    if [[ $IS_DESKTOP -eq 0 ]]; then
        args+=("lite")
    fi
    if [[ "$ROTATE" != "0" ]]; then
        args+=("$ROTATE")
    fi

    log_info "Running ${repo_dir}/LCD35-show ${args[*]:-}..."
    if [[ $NO_REBOOT -eq 1 ]]; then
        local patched="${repo_dir}/LCD35-show.noreboot"
        sed 's/^[[:space:]]*sudo[[:space:]]\+reboot/# reboot suppressed (--no-reboot)/g; s/^[[:space:]]*reboot/# reboot suppressed (--no-reboot)/g' \
            "${repo_dir}/LCD35-show" > "$patched"
        chmod +x "$patched"
        (cd "$repo_dir" && bash "$patched" ${args[@]+"${args[@]}"})
    else
        (cd "$repo_dir" && bash ./LCD35-show ${args[@]+"${args[@]}"})
    fi
}

# ------------------------------------------------------------------------------
# Maintenance: --fix-ads7846 & --uninstall
# ------------------------------------------------------------------------------
fix_ads7846() {
    log_info "Removing dtoverlay=ads7846 from ${CONFIG_TXT} (Wiki 3.3.1 apt upgrade fix)..."
    init_backup_dir
    backup_file "$CONFIG_TXT"
    sed -i '/^[[:space:]]*dtoverlay=ads7846/d' "$CONFIG_TXT"
    log_ok "Removed dtoverlay=ads7846 lines from ${CONFIG_TXT}."
}

run_uninstall() {
    log_info "Uninstalling Waveshare 3.5inch RPi LCD (A) configuration..."
    strip_managed_block "$CONFIG_TXT"
    restore_commented_config_lines "$CONFIG_TXT"
    strip_managed_block "${TARGET_HOME}/.bash_profile"
    strip_managed_block "/etc/rc.local"

    systemctl disable waveshare35a-fb-sync.service 2>/dev/null || true
    rm -f /etc/systemd/system/waveshare35a-fb-sync.service
    rm -f /usr/local/sbin/waveshare35a-fb-sync.sh
    systemctl daemon-reload 2>/dev/null || true

    rm -f /usr/share/X11/xorg.conf.d/99-calibration.conf
    rm -f /usr/share/X11/xorg.conf.d/99-fbturbo.~
    rm -f /etc/X11/xorg.conf.d/98-spi-screen.conf
    rm -f /etc/X11/xorg.conf.d/99-fbdev.conf
    rm -f /usr/local/bin/fbcp
    rm -f /usr/bin/toggle-matchbox-keyboard.sh
    rm -f /usr/local/share/applications/toggle-matchbox-keyboard.desktop

    local polkit_override="${TARGET_HOME}/.config/autostart/lxpolkit.desktop"
    if [[ -f "$polkit_override" ]] && grep -qF "$MARKER_BEGIN" "$polkit_override" 2>/dev/null; then
        rm -f "$polkit_override"
    fi

    if [[ -f /usr/share/X11/xorg.conf.d/99-fbturbo.conf.bak ]]; then
        mv -f /usr/share/X11/xorg.conf.d/99-fbturbo.conf.bak /usr/share/X11/xorg.conf.d/99-fbturbo.conf
    fi
    if [[ -f /usr/share/X11/xorg.conf.d/20-noglamor.conf.bak ]]; then
        mv -f /usr/share/X11/xorg.conf.d/20-noglamor.conf.bak /usr/share/X11/xorg.conf.d/20-noglamor.conf
    fi

    if [[ -d "${BACKUP_BASE}/latest" && -f "${BACKUP_BASE}/latest/etc/X11/Xwrapper.config" ]]; then
        cp -a "${BACKUP_BASE}/latest/etc/X11/Xwrapper.config" /etc/X11/Xwrapper.config
    fi

    if [[ -d "${BACKUP_BASE}/latest" ]]; then
        log_info "Original file snapshots remain available in: $(readlink -f "${BACKUP_BASE}/latest")"
    fi
    log_ok "Uninstall completed. Reboot to return to normal HDMI output."
}

# ------------------------------------------------------------------------------
# Main Entrypoint
# ------------------------------------------------------------------------------
main() {
    parse_args "$@"

    if [[ $EUID -ne 0 && $DRY_RUN -eq 0 ]]; then
        log_err "Please run this script with sudo or as root."
        exit 1
    fi

    detect_environment
    print_summary

    if [[ $DRY_RUN -eq 1 ]]; then
        log_info "[DRY-RUN] No files were modified."
        exit 0
    fi

    if [[ $DO_FIX_ADS7846 -eq 1 ]]; then
        fix_ads7846
        exit 0
    fi

    if [[ $DO_UNINSTALL -eq 1 ]]; then
        run_uninstall
        if [[ $NO_REBOOT -eq 0 ]]; then
            log_info "Rebooting in 5 seconds... (Ctrl+C to cancel)"
            sleep 5
            reboot
        fi
        exit 0
    fi

    init_backup_dir

    case "$RESOLVED_MODE" in
        bookworm-desktop) run_bookworm_desktop ;;
        bookworm-lite)    run_bookworm_lite ;;
        bullseye-64)      run_bullseye_64 ;;
        legacy-lcdshow)   run_legacy_lcdshow ;;
    esac

    if [[ $ENABLE_KEYBOARD -eq 1 ]]; then
        install_virtual_keyboard
    fi

    echo ""
    log_ok "Setup completed successfully! Backups saved to: ${BACKUP_DIR}"
    if [[ $ENABLE_CAMERA -eq 1 ]]; then
        log_info "Camera test command after reboot: libcamera-hello --qt-preview"
    fi
    log_info "To fine-tune touch calibration later: DISPLAY=:0 xinput_calibrator"

    if [[ $NO_REBOOT -eq 0 ]]; then
        log_info "Rebooting in 5 seconds... (Press Ctrl+C to cancel)"
        sleep 5
        reboot
    else
        log_info "Automatic reboot skipped (--no-reboot). Please run 'sudo reboot' to apply changes."
    fi
}

main "$@"
