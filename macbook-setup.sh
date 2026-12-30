#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# macbook-setup.sh — post-install setup for Linux on the 2017 12-inch MacBook (MacBook10,1)
#
# Works on Linux Mint 27 (Cinnamon), LMDE 7 (Cinnamon) and Debian 13 (GNOME); detects
# which one it runs on.
# Meant for a clean install: everything it downloads or builds goes to
# /usr/local/src/macbook on that system. Each step is safe to re-run.
#
# DRIVERS & HARDWARE                           ./macbook-setup.sh hardware   (all of these)
#   suspend     Deep sleep (S3), lid close, SSD and graphics settings, Wi-Fi sleep fix
#   keylight    Keyboard backlight: off during sleep, F5/F6 keys work at every login
#   battery [N] Battery charge limit (default 80%), applesmc-next via DKMS
#   audio       Speakers and headphones: patched Cirrus driver
#   bluetooth   Bluetooth: patched hci_uart driver
#   camera      FaceTime HD camera: facetimehd driver via DKMS + Apple firmware
#
# UTILITIES                                    ./macbook-setup.sh utils      (all of these)
#   trackpad    Trackpad window and Mac-like curve (Cinnamon: macbook-trackpad, curve on X11 only;
#               GNOME: Trackpad Curve app)
#   keyidle     Keyboard light fades out after inactivity, back on at the first key (like a Mac)
#   grubtheme   Linux Mint boot menu theme, large-text version for the HiDPI screen,
#               and a scaled-up login window (Linux Mint, LMDE)
#
# MAINTENANCE
#   rebuild     After a kernel update: rebuild the speaker and Bluetooth drivers
#   status      Show what is installed and active
#   check-update  See whether GitHub has a newer version of this script (changes nothing)
#   version     Show the version of this script
#
# Run everything (hardware + utilities):       ./macbook-setup.sh
# Run single steps:                            ./macbook-setup.sh audio camera
# Run as your normal user; it asks for your sudo password. The script checks the model,
# the system (Mint 27, LMDE 7 or Debian 13) and the kernel (7.0 on Mint, 6.12 on LMDE and
# Debian) before changing anything.
#
# Not done by the script (see the setup guide): wiping macOS, installing Linux,
# the NVRAM reset, the first-boot audio check in text mode, reboots or logouts.

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Debian does not put /usr/sbin on a normal user's PATH (modinfo, dkms live there)
case ":$PATH:" in *:/usr/sbin:*) ;; *) PATH="$PATH:/usr/sbin:/sbin" ;; esac

# ---------- version ----------
# Date of the release; raise it with every change published on GitHub, as check-update
# compares it with the one there. A second release on the same day adds .1
VERSION="2026.12.30"
PROJECT_URL="https://github.com/tittoproject/macbook12-mint"
UPDATE_URL="${UPDATE_URL:-https://raw.githubusercontent.com/tittoproject/macbook12-mint/main/macbook-setup.sh}"

# ---------- settings ----------
# Sleep mode: deep (S3) measured ~2.5%/h on LMDE on 22 Nov 2026, s2idle ~4.9%/h (the
# chip never reaches its deep idle state there). On Debian 13 + GNOME the same evening,
# deep sleep returned within ~15 ms of entering S3 even with every wake source off,
# so Debian defaults to s2idle until that is solved. Mint 27 uses deep, like LMDE (not
# measured there yet). Default is set per OS below
# (after detection); override for one run with: SLEEP_MODE=deep ./macbook-setup.sh suspend
SLEEP_MODE="${SLEEP_MODE:-}"
CHARGE_LIMIT_DEFAULT=80                       # Linux stops at or just below this value
REPO_URL="https://github.com/fanks/macbook12-linux.git"
# Everything the script downloads or builds goes to a system folder owned by you
# (/usr/local/src is the standard place for locally built software; the driver
# builds must run as your user, not root). Each system keeps its own copy.
WORK_DIR="/usr/local/src/macbook"
REPO_DIR="$WORK_DIR/macbook12-linux"
REPO_BRANCH="local-fixes"                     # shared by the LMDE and Debian scripts
REPO_COMMIT_MINT="461270478f8db22e2561c54376820a44558e8cff"   # version macbook-kernel-mint.py was written for
MINT_BUILDER="$SCRIPT_DIR/macbook-kernel-mint.py"
APPLESMC_URL="https://github.com/c---/applesmc-next"
APPLESMC_TAG="0.1.6"
# Mint: 0.1.6 also replaces the kernel's battery driver (sbs) with an older copy that
# crashes on kernel 7.0, leaving no battery at all. This version (upstream pull request
# 23) keeps the kernel's own battery driver and only adds the charge limit.
APPLESMC_MINT_COMMIT="a814e5c0067c6d89ba96f76e937ea3a928a41d89"
APPLESMC_MINT_VERSION="0.1.6-gita814e5c"
KERNEL="$(uname -r)"
# Wait for the package lock instead of failing when PackageKit (GNOME) or
# mintupdate (LMDE) is refreshing in the background
APT="apt-get -o DPkg::Lock::Timeout=600"
BAT="/sys/class/power_supply/BAT0"

# ---------- helpers ----------
info() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mOK\033[0m  %s\n' "$*"; }
warn() { printf '    \033[33m!!\033[0m  %s\n' "$*"; }
die()  { printf '\n\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

# Write a root-owned config file only if its content differs; back up a different existing file.
# Returns 0 if the file changed, 1 if it was already correct.
write_file() {
    local path="$1" content="$2"
    if [[ -f "$path" ]] && [[ "$(sudo cat "$path")" == "$content" ]]; then
        ok "$path already correct"
        return 1
    fi
    if [[ -e "$path" ]]; then
        sudo cp -a "$path" "$path.bak.$(date +%Y%m%d%H%M%S)"
        warn "$path differed; old version backed up next to it"
    fi
    sudo mkdir -p "$(dirname "$path")"
    printf '%s\n' "$content" | sudo tee "$path" >/dev/null
    ok "wrote $path"
    return 0
}

# Create the work folder, owned by you
prepare_workdir() {
    local me
    me="$(id -un)"
    [[ -d "$WORK_DIR" ]] || sudo mkdir -p "$WORK_DIR"
    [[ "$(stat -c %U "$WORK_DIR")" == "$me" ]] || sudo chown "$me": "$WORK_DIR"
    ok "Downloads and builds: $WORK_DIR"
}

os_field() { awk -F= -v k="$1" '$1==k {gsub(/"/, "", $2); print $2}' /etc/os-release; }

in_gnome_wayland() {
    [[ "${XDG_CURRENT_DESKTOP:-}" == *GNOME* && "${XDG_SESSION_TYPE:-}" == wayland ]]
}

# mint = Linux Mint 27, debian = plain Debian 13, lmde = LMDE 7 (or another Debian 13 base)
detect_os() {
    if [[ "$(os_field ID)" == linuxmint && "$(os_field VERSION_ID)" == 27 ]]; then
        echo mint
    elif [[ "$(os_field ID)" == debian && "$(os_field VERSION_ID)" == 13 ]]; then
        echo debian
    elif grep -q '^13' /etc/debian_version 2>/dev/null; then
        echo lmde
    else
        echo unsupported
    fi
}
OS="$(detect_os)"
# The Cirrus driver was split up in kernel 6.17; the CS4208 part is now cs420x
if [[ "$OS" == mint ]]; then AUDIO_MODULE=snd_hda_codec_cs420x; else AUDIO_MODULE=snd_hda_codec_cirrus; fi
if [[ -z "$SLEEP_MODE" ]]; then
    if [[ "$OS" == debian ]]; then SLEEP_MODE="s2idle"; else SLEEP_MODE="deep"; fi
fi
[[ "$SLEEP_MODE" == deep || "$SLEEP_MODE" == s2idle ]] || { echo "SLEEP_MODE must be deep or s2idle" >&2; exit 1; }

# ---------- 1. checks ----------
preflight() {
    info "Checking the system"
    [[ $EUID -ne 0 ]] || die "Run as your normal user, not with sudo. The script calls sudo itself."
    command -v sudo >/dev/null || die "sudo is not installed."
    local model
    model="$(cat /sys/class/dmi/id/product_name 2>/dev/null || true)"
    [[ "$model" == "MacBook10,1" ]] || die "This script is only for the 2017 12-inch MacBook (MacBook10,1); found '$model'."
    ok "Model: $model"
    [[ "$OS" != unsupported ]] || die "Needs Linux Mint 27, LMDE 7 or Debian 13 (found: $(os_field PRETTY_NAME))."
    ok "OS: $(os_field PRETTY_NAME) (Debian $(cat /etc/debian_version)) -> $OS"
    if [[ "$OS" == mint ]]; then
        [[ "$KERNEL" =~ ^7\.0\.0-[0-9]+-generic$ ]] || die "Needs Ubuntu's 7.0 generic kernel; running $KERNEL."
    else
        [[ "$KERNEL" =~ ^6\.12\.[0-9]+.*-amd64$ ]] || die "Needs Debian's 6.12 amd64 kernel; running $KERNEL."
    fi
    ok "Kernel: $KERNEL"
    if [[ "$OS" == debian ]]; then
        if in_gnome_wayland; then ok "Session: GNOME on Wayland"; else warn "Not in a GNOME Wayland session: the Trackpad Curve app will be skipped"; fi
    fi
    sudo -v || die "sudo authentication failed."
    prepare_workdir
}

# ---------- 2. packages ----------
install_packages() {
    info "Installing packages"
    sudo $APT update
    # The compiler version the kernel was built with
    local gcc=gcc-14
    [[ "$OS" == mint ]] && gcc=gcc-15
    sudo $APT install -y \
        git build-essential "$gcc" binutils curl xz-utils bzip2 python3 kmod \
        initramfs-tools mokutil dkms bluez \
        wireplumber pipewire-pulse alsa-utils sound-theme-freedesktop \
        "linux-headers-$KERNEL"
    if [[ "$OS" == debian ]]; then
        sudo $APT install -y libinput-dev python3-gi python3-gi-cairo gir1.2-gtk-4.0 gir1.2-adw-1
    fi
    # On Mint the Wi-Fi firmware is part of linux-firmware, which is always installed
    if [[ "$OS" != mint ]] && ! dpkg -s firmware-brcm80211 >/dev/null 2>&1; then
        sudo $APT install -y firmware-brcm80211 \
            && ok "Wi-Fi firmware installed" \
            || warn "firmware-brcm80211 not available: enable the 'non-free-firmware' component if Wi-Fi does not work"
    fi
    ok "Packages installed"
}

# ---------- 3. suspend + lid ----------
setup_suspend() {
    info "Suspend and lid close"
    write_file /etc/udev/rules.d/80-macbook12-nvme.rules \
'# Keep the Apple SSD (106b:2003) out of D3cold, a state it can fail to wake from
ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x106b", ATTR{device}=="0x2003", ATTR{[dmi/id]product_name}=="MacBook10,1", TEST=="d3cold_allowed", ATTR{d3cold_allowed}="0"' || true

    if [[ "$OS" == mint ]]; then
        setup_suspend_mint
    elif write_file /etc/default/grub.d/80-macbook12-suspend.cfg \
'# Suspend parameters for the 12-inch MacBook (fanks/macbook12-linux; deep sleep tested 22 Nov 2026)
GRUB_CMDLINE_LINUX_DEFAULT="$GRUB_CMDLINE_LINUX_DEFAULT mem_sleep_default='"$SLEEP_MODE"' i915.enable_psr=0 nvme.noacpi=1"'; then
        sudo update-grub
        ok "GRUB updated"
    fi

    write_file /etc/systemd/logind.conf.d/80-macbook12-lid.conf \
'[Login]
HandleLidSwitch=suspend
HandleLidSwitchExternalPower=suspend
HandleLidSwitchDocked=ignore' || true

    [[ "$OS" == debian ]] || setup_lid_wake

    # Apply the SSD setting now too, so it works before the next reboot
    local dev
    for dev in /sys/bus/pci/devices/*; do
        if [[ "$(cat "$dev/vendor" 2>/dev/null)" == "0x106b" && "$(cat "$dev/device" 2>/dev/null)" == "0x2003" && -e "$dev/d3cold_allowed" ]]; then
            echo 0 | sudo tee "$dev/d3cold_allowed" >/dev/null && ok "SSD d3cold disabled for this session"
        fi
    done
    warn "Reboot for the sleep, graphics, SSD and lid settings to take effect."
}

# Mint: the same settings as the boot parameters, but as module options and a systemd
# setting. Next to another Linux, the boot menu often belongs to that system and Mint's
# own GRUB settings are never read; these files work with any boot menu.
LID_HOOK=/usr/lib/systemd/system-sleep/93-lid-wake
setup_suspend_mint() {
    write_file /etc/systemd/sleep.conf.d/80-macbook12.conf \
"# Sleep mode for the 12-inch MacBook (MacBook setup script)
[Sleep]
SuspendState=mem
MemorySleepMode=$SLEEP_MODE" || true
    if write_file /etc/modprobe.d/80-macbook12-suspend.conf \
'# Sleep fixes for the 12-inch MacBook (MacBook setup script)
options nvme noacpi=1
options i915 enable_psr=0'; then
        # Both drivers can load from the initramfs, so the options must be in there too
        sudo update-initramfs -u -k "$KERNEL"
        ok "initramfs updated"
    fi
}

# Mint and LMDE (not Debian, where the script uses s2idle)
setup_lid_wake() {
    # Deep sleep started with the lid open ends after about 3 seconds: the lid sensor
    # wakes the Mac (tested on Mint 27 and LMDE 7, 30 Dec 2026). With the lid closed
    # it is left alone, so opening the lid still wakes the Mac.
    put_root_file "$LID_HOOK" 755 \
'#!/bin/sh
# Installed by the MacBook 12 setup script.
# Going to sleep with the lid open: stop the lid sensor from waking the Mac at once.
# The power button still wakes it. The setting is restored on wake.
wake=/sys/bus/platform/devices/PNP0C0D:00/power/wakeup
lid=/proc/acpi/button/lid/LID0/state
state=/run/macbook12-lid-wake
case "$1" in
  pre)
    if grep -qs open "$lid" && [ "$(cat "$wake" 2>/dev/null)" = enabled ]; then
      echo disabled > "$wake" && : > "$state"
    fi ;;
  post)
    if [ -e "$state" ]; then
      echo enabled > "$wake"
      rm -f "$state"
    fi ;;
esac
exit 0'
}

# ---------- 4. battery charge limit ----------
install_applesmc_mint() {
    local v="$APPLESMC_MINT_VERSION" src="/usr/src/applesmc-next-$APPLESMC_MINT_VERSION" tmp
    if dkms status "applesmc-next/$APPLESMC_TAG" 2>/dev/null | grep -q .; then
        sudo dkms remove "applesmc-next/$APPLESMC_TAG" --all
        ok "Removed applesmc-next $APPLESMC_TAG (its battery driver crashes on kernel 7.0)"
    fi
    if dkms status -k "$KERNEL" "applesmc-next/$v" 2>/dev/null | grep -q installed; then
        ok "applesmc-next $v already installed"
    else
        if [[ ! -f "$src/dkms.conf" ]]; then
            tmp="$(mktemp -d)"
            git init --quiet "$tmp/applesmc-next"
            git -C "$tmp/applesmc-next" fetch --quiet --depth 1 "$APPLESMC_URL" "$APPLESMC_MINT_COMMIT" \
                || die "Could not download applesmc-next $APPLESMC_MINT_COMMIT"
            git -C "$tmp/applesmc-next" checkout --quiet "$APPLESMC_MINT_COMMIT"
            rm -rf "$tmp/applesmc-next/.git"
            sed -i "s/@_PKGBASE@/applesmc-next/; s/@PKGVER@/$v/" "$tmp/applesmc-next/dkms.conf"
            sudo mkdir -p "$src"
            sudo cp -r "$tmp/applesmc-next/." "$src/"
            rm -rf "$tmp"
        fi
        sudo dkms install "applesmc-next/$v" -k "$KERNEL" \
            || die "applesmc-next build failed; see /var/lib/dkms/applesmc-next/$v/build/make.log"
        ok "applesmc-next $v installed (DKMS rebuilds it on kernel updates)"
    fi
    # The battery itself must stay with the kernel's own driver
    case "$(modinfo -n sbs 2>/dev/null)" in
        */kernel/drivers/acpi/sbs.ko*) ok "Battery driver: the kernel's own" ;;
        *) die "The kernel's own battery driver (sbs) is not selected: $(modinfo -n sbs 2>&1)" ;;
    esac
}

setup_battery() {
    local limit="${1:-$CHARGE_LIMIT_DEFAULT}"
    [[ "$limit" =~ ^[0-9]+$ ]] && (( limit >= 50 && limit <= 100 )) || die "Charge limit must be 50-100."
    info "Battery charge limit ($limit%)"

    if [[ "$OS" == mint ]]; then
        install_applesmc_mint
    elif ! sudo dkms status "applesmc-next/$APPLESMC_TAG" 2>/dev/null | grep -q installed; then
        local src="/usr/src/applesmc-next-$APPLESMC_TAG"
        if [[ ! -d "$src" ]]; then
            sudo git clone --depth 1 --branch "$APPLESMC_TAG" "$APPLESMC_URL" "$src"
        fi
        # The project's dkms.conf ships with placeholders; fill in name and version
        sudo sed -i "s/@_PKGBASE@/applesmc-next/; s/@PKGVER@/$APPLESMC_TAG/" "$src/dkms.conf"
        sudo dkms install "applesmc-next/$APPLESMC_TAG" \
            || die "applesmc-next build failed; see /var/lib/dkms/applesmc-next/$APPLESMC_TAG/build/make.log"
        ok "applesmc-next $APPLESMC_TAG installed (DKMS rebuilds it on kernel updates)"
    else
        ok "applesmc-next $APPLESMC_TAG already installed"
    fi

    if [[ -e "$BAT/charge_control_end_threshold" ]]; then
        echo "$limit" | sudo tee "$BAT/charge_control_end_threshold" >/dev/null
        ok "Charge limit set to $(cat "$BAT/charge_control_end_threshold")% (stored in the SMC, survives reboots)"
    else
        warn "The charge-limit setting appears after a reboot. Then run: $0 battery $limit"
    fi
}

# ---------- 5. fanks/macbook12-linux repo, with local fixes ----------
prepare_repo() {
    info "Preparing the fanks/macbook12-linux scripts in $REPO_DIR"
    mkdir -p "$WORK_DIR"
    if [[ ! -d "$REPO_DIR/.git" ]]; then
        git clone "$REPO_URL" "$REPO_DIR"
    fi
    cd "$REPO_DIR"
    if [[ "$OS" == mint ]]; then
        # Mint uses the unchanged, pinned version through macbook-kernel-mint.py
        [[ -f "$MINT_BUILDER" ]] || die "macbook-kernel-mint.py not found next to this script ($SCRIPT_DIR)"
        git cat-file -e "$REPO_COMMIT_MINT^{commit}" 2>/dev/null || git fetch --quiet origin
        git checkout --quiet "$REPO_COMMIT_MINT"
        ok "Using fanks/macbook12-linux ${REPO_COMMIT_MINT:0:7}"
        return
    fi
    # Older versions of these scripts used the branch name 'lmde'; carry it over
    if ! git rev-parse --verify --quiet "$REPO_BRANCH" >/dev/null \
       && git rev-parse --verify --quiet lmde >/dev/null; then
        git branch -m lmde "$REPO_BRANCH"
        ok "Renamed branch 'lmde' to '$REPO_BRANCH'"
    fi
    if git rev-parse --verify --quiet "$REPO_BRANCH" >/dev/null; then
        git switch --quiet "$REPO_BRANCH"
    else
        git switch --quiet -c "$REPO_BRANCH"
    fi

    python3 - <<'EOF'
from pathlib import Path
p = Path("scripts/lib/kernel.py")
s = p.read_text()
patches = [
    # 1) Accept any Debian 13 base (LMDE 7 as well as Debian 13), not only ID=debian
    ('if release.get("ID", "").strip(\'"\') != "debian" or release.get("VERSION_ID", "").strip(\'"\') != "13":',
     'if not Path("/etc/debian_version").read_text().startswith("13"):'),
    # 2) Macs without Secure Boot: mokutil exits with an error; treat that as "off"
    ('    output = run("mokutil", "--sb-state")\n',
     '    try:\n        output = run("mokutil", "--sb-state")\n    except subprocess.CalledProcessError:\n        output = "SecureBoot not supported"\n'),
]
for old, new in patches:
    if new in s:
        continue
    if old not in s:
        raise SystemExit("kernel.py has changed upstream; patches need review")
    s = s.replace(old, new)
p.write_text(s)
print("    patches in place")
EOF
    if ! git diff --quiet; then
        git -c user.name="macbook12-setup" -c user.email="setup@localhost" \
            commit --quiet -am "Accept any Debian 13 base and Macs without Secure Boot"
        ok "Patches committed on branch '$REPO_BRANCH'"
    else
        ok "Patches already committed on branch '$REPO_BRANCH'"
    fi
}

# Run one driver action (build, install) with the right tool for this system
driver_tool() {
    local component="$1" action="$2"
    shift 2
    if [[ "$OS" == mint ]]; then
        local -a cmd=(python3 "$MINT_BUILDER" "$REPO_DIR/scripts/lib/kernel.py" "$component" "$action" "$@")
        if [[ "$action" == build ]]; then "${cmd[@]}"; else sudo "${cmd[@]}"; fi
    elif [[ "$action" == build ]]; then
        "./scripts/$component-build.sh" "$@"
    else
        sudo "./scripts/$component-$action.sh" "$@"
    fi
}

# Build + install one override (audio or bluetooth) for the running kernel
install_override() {
    local component="$1" module="$2"
    local build_dir="$WORK_DIR/macbook12-$component-$KERNEL"
    info "$component driver for $KERNEL"
    cd "$REPO_DIR"

    if modinfo -n "$module" 2>/dev/null | grep -q 'updates/macbook12-linux'; then
        ok "$component override already installed for this kernel"
        return
    fi

    if [[ -d "$build_dir" && ! -f "$build_dir/manifest.json" ]]; then
        die "$build_dir exists but holds no finished build. Remove it and run again."
    fi
    if [[ ! -d "$build_dir" ]]; then
        # Reuse the 150-200 MB kernel source package from another build for this kernel
        local debs=("$WORK_DIR"/macbook12-*-"$KERNEL"/linux-source-*_*.deb)
        if [[ -f "${debs[0]}" ]]; then
            ok "Reusing kernel source package ${debs[0]}"
            driver_tool "$component" build "$build_dir" --source-deb "${debs[0]}"
        else
            driver_tool "$component" build "$build_dir"
        fi
    else
        ok "Reusing existing build in $build_dir"
    fi

    if [[ "$component" == audio ]]; then
        # Safety: start the new driver muted and quiet
        wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.05 2>/dev/null || true
        wpctl set-mute @DEFAULT_AUDIO_SINK@ 1 2>/dev/null || true
        warn "Volume set to 5% and muted before installing the audio driver"
    fi

    driver_tool "$component" install --dry-run --update-initramfs "$build_dir"
    driver_tool "$component" install --update-initramfs "$build_dir"
    # Refresh the module index so modprobe/modinfo find the new driver (it was
    # left incomplete after the 6.12.118 update on 23 Nov 2026)
    sudo depmod -a "$KERNEL"
    ok "$component override installed; active after a full shutdown and power-on"
}

setup_audio()     { prepare_repo; install_override audio "$AUDIO_MODULE"; }
setup_bluetooth() { prepare_repo; install_override bluetooth hci_uart; }

# ---------- utilities: trackpad curve ----------
# Same Mac-like acceleration curve as the repository's Trackpad Curve app (precise slow
# movements, more travel for fast swipes). On X11 (Cinnamon) the macbook-trackpad tool
# next to this script applies it through xinput and keeps it applied; on Debian + GNOME
# on Wayland the repository's app is used, since xinput cannot reach Wayland.
TRACKPAD_TOOL=/usr/local/bin/macbook-trackpad
TRACKPAD_AUTOSTART="$HOME/.config/autostart/macbook-trackpad.desktop"
TRACKPAD_MENU="$HOME/.local/share/applications/macbook-trackpad.desktop"
setup_trackpad() {
    info "Trackpad curve"
    # On Cinnamon's Wayland session the window still sets speed, scrolling and tapping
    if [[ "${XDG_SESSION_TYPE:-}" == x11 || "${XDG_CURRENT_DESKTOP:-}" == *Cinnamon* ]]; then
        local src="$SCRIPT_DIR/macbook-trackpad"
        [[ -f "$src" ]] || die "macbook-trackpad not found next to this script ($SCRIPT_DIR)"
        sudo $APT install -y xinput python3 python3-gi python3-gi-cairo gir1.2-gtk-3.0
        if ! cmp -s "$src" "$TRACKPAD_TOOL"; then
            sudo install -m 755 "$src" "$TRACKPAD_TOOL"
            ok "Installed $TRACKPAD_TOOL"
        fi
        mkdir -p "$(dirname "$TRACKPAD_AUTOSTART")"
        cat > "$TRACKPAD_AUTOSTART" <<'EOF'
[Desktop Entry]
Type=Application
Name=MacBook trackpad curve
Comment=Keeps the Mac-like trackpad acceleration curve applied (macbook-trackpad)
Exec=/usr/local/bin/macbook-trackpad watch
X-GNOME-Autostart-enabled=true
NoDisplay=true
EOF
        mkdir -p "$(dirname "$TRACKPAD_MENU")"
        cat > "$TRACKPAD_MENU" <<'EOF'
[Desktop Entry]
Type=Application
Name=MacBook Trackpad
Comment=Pointer speed, Mac-like curve, scrolling and tapping
Exec=/usr/local/bin/macbook-trackpad gui
Icon=input-touchpad
Terminal=false
Categories=Settings;HardwareSettings;
EOF
        if [[ "${XDG_SESSION_TYPE:-}" != x11 ]]; then
            ok "Trackpad settings installed; open MacBook Trackpad in the app menu"
            warn "The Mac-like curve needs the session 'Cinnamon' (not 'Cinnamon (Wayland)'); it starts there by itself"
            return
        fi
        "$TRACKPAD_TOOL" on
        if ! pgrep -u "$(id -u)" -f "macbook-trackpad watch" >/dev/null; then
            setsid "$TRACKPAD_TOOL" watch >/dev/null 2>&1 < /dev/null &
        fi
        ok "Trackpad curve active and kept applied at every login; adjust it in the app menu: MacBook Trackpad"
    elif [[ "$OS" == debian ]] && in_gnome_wayland; then
        prepare_repo
        python3 scripts/trackpad.py check
        python3 scripts/trackpad.py install
        ok "Trackpad Curve installed; sign out and back in, then open 'Trackpad Curve'"
    else
        warn "Skipped: needs an X11 session (Cinnamon) or Debian with GNOME on Wayland"
    fi
}

# ---------- utilities: keyboard light timeout ----------
# Like a Mac: the keyboard backlight fades out after a while without typing or trackpad
# use and comes back at the first keypress or touch. Desktops only dim the screen, so the
# macbook-keylight tool next to this script does it, as a small system service (reading
# the keyboard needs root). Timeout in /etc/macbook-keylight.conf (default 30 s).
KEYLIGHT_TOOL=/usr/local/bin/macbook-keylight
KEYLIGHT_UNIT=/etc/systemd/system/macbook-keylight.service
KEYLIGHT_CONF=/etc/macbook-keylight.conf
setup_keyidle() {
    info "Keyboard light timeout"
    local src="$SCRIPT_DIR/macbook-keylight" changed=""
    [[ -f "$src" ]] || die "macbook-keylight not found next to this script ($SCRIPT_DIR)"
    if ! cmp -s "$src" "$KEYLIGHT_TOOL"; then
        sudo install -m 755 "$src" "$KEYLIGHT_TOOL"
        ok "Installed $KEYLIGHT_TOOL"
        changed=1
    fi
    if ! sudo test -f "$KEYLIGHT_CONF"; then
        sudo "$KEYLIGHT_TOOL" timeout 30 >/dev/null
        ok "Timeout set to 30 s (change it in the GUI, or: sudo macbook-keylight timeout SECONDS)"
    fi
    if write_file "$KEYLIGHT_UNIT" "[Unit]
Description=Mac-like keyboard backlight timeout (MacBook setup script)
After=systemd-udevd.service

[Service]
ExecStart=/usr/bin/python3 $KEYLIGHT_TOOL run
Restart=on-failure
RestartSec=5
Nice=10

[Install]
WantedBy=multi-user.target"; then
        changed=1
        sudo systemctl daemon-reload
    fi
    sudo systemctl enable --quiet macbook-keylight.service
    if [[ -n "$changed" ]] || ! systemctl is-active --quiet macbook-keylight.service; then
        sudo systemctl restart macbook-keylight.service
    fi
    ok "Keyboard light timeout: $(systemctl is-active macbook-keylight.service), $("$KEYLIGHT_TOOL" status | awk '/^Timeout/{print "off after " $2 " s" ($2 == 0 ? " (never)" : "")}')"
}

# ---------- utilities: boot menu theme ----------
# Linux Mint's GRUB theme, large-text ("2k") version: readable on the 2304x1440 screen,
# where the default boot menu text is tiny. On Mint and LMDE it comes from Mint's repository;
# on Debian the same package file is downloaded from Mint's server.
GRUB_THEME_PKG=grub2-theme-mint-2k
GRUB_THEME_DEB_URL="https://packages.linuxmint.com/pool/main/g/grub2-theme-mint/grub2-theme-mint-2k_1.2.3_all.deb"
GRUB_THEME_CFG=/etc/default/grub.d/85-macbook-grub-theme.cfg
setup_grub_theme() {
    info "Boot menu theme (Linux Mint, large text)"
    # Without a grub.cfg here, another system's GRUB starts this one. Do not create one:
    # that system would then copy its version-specific kernel entries, which go stale.
    if [[ "$OS" == mint && ! -e /boot/grub/grub.cfg ]]; then
        warn "Skipped: the boot menu belongs to another Linux on this Mac; run this step there"
        setup_login_hidpi
        return
    fi
    if dpkg -s "$GRUB_THEME_PKG" >/dev/null 2>&1; then
        ok "$GRUB_THEME_PKG already installed"
    elif apt-cache show "$GRUB_THEME_PKG" >/dev/null 2>&1; then
        sudo $APT install -y "$GRUB_THEME_PKG"
    else
        sudo $APT install -y curl
        local tmp
        tmp="$(mktemp -d)"
        curl -fsSL -o "$tmp/$GRUB_THEME_PKG.deb" "$GRUB_THEME_DEB_URL" \
            || die "Download failed: $GRUB_THEME_DEB_URL"
        sudo $APT install -y "$tmp/$GRUB_THEME_PKG.deb"
        rm -rf "$tmp"
    fi
    local theme
    theme="$(find /boot/grub/themes -maxdepth 2 -name theme.txt -path '*mint*' 2>/dev/null | sort | tail -1)"
    [[ -n "$theme" ]] || die "Theme files not found under /boot/grub/themes"
    # The package normally points GRUB to its theme itself; if nothing does, set it here
    if ! grep -rqs '^GRUB_THEME=' /etc/default/grub /etc/default/grub.d/ || [[ -f "$GRUB_THEME_CFG" ]]; then
        write_file "$GRUB_THEME_CFG" "# Boot menu theme (MacBook setup script)
GRUB_THEME=\"$theme\"" || true
    fi
    sudo update-grub
    ok "Boot menu theme: $theme (visible at the next start)"
    setup_login_hidpi
}

# The Mint and LMDE login window (slick-greeter) does not scale up by itself on the
# 2304x1440 screen, so its text is tiny; Cinnamon scales only after login.
# Same as Login Window > Settings > HiDPI support. Tested on LMDE 7, 3 Dec 2026.
LOGIN_CONF=/etc/lightdm/slick-greeter.conf
setup_login_hidpi() {
    info "Login window scaling (HiDPI)"
    if ! dpkg -s slick-greeter >/dev/null 2>&1; then
        ok "slick-greeter not installed (not Mint or LMDE): skipped"
        return
    fi
    if sudo grep -qs '^enable-hidpi=on' "$LOGIN_CONF"; then
        ok "Login window HiDPI already on"
        return
    fi
    if sudo test -f "$LOGIN_CONF"; then
        sudo cp -a "$LOGIN_CONF" "$LOGIN_CONF.bak.$(date +%Y%m%d%H%M%S)"
    fi
    if sudo grep -qs '^enable-hidpi=' "$LOGIN_CONF"; then
        sudo sed -i 's/^enable-hidpi=.*/enable-hidpi=on/' "$LOGIN_CONF"
    elif sudo grep -qs '^\[Greeter\]' "$LOGIN_CONF"; then
        sudo sed -i '/^\[Greeter\]/a enable-hidpi=on' "$LOGIN_CONF"
    else
        printf '[Greeter]\nenable-hidpi=on\n' | sudo tee -a "$LOGIN_CONF" >/dev/null
    fi
    ok "Login window HiDPI on (visible at the next login screen)"
}

# ---------- Wi-Fi sleep fix ----------
# The Broadcom Wi-Fi (brcmfmac) can time out entering D3 ("Timeout on response
# for entering D3 substate", error -5) and abort every suspend attempt.
# Unloading the driver before sleep and reloading it on wake avoids that.
WIFI_HOOK=/usr/lib/systemd/system-sleep/90-brcmfmac
setup_wifi_sleep() {
    info "Wi-Fi sleep fix (unload Broadcom driver during sleep)"
    local hook
    hook='#!/bin/sh
# Installed by the MacBook 12 setup script.
# Broadcom Wi-Fi on the 12" MacBook can fail to enter D3 and abort suspend.
# Unload the driver before sleep, reload it after wake.
case "$1" in
  pre)
    for m in brcmfmac_wcc brcmfmac_bca brcmfmac_cyw brcmfmac; do
      modprobe -r "$m" 2>/dev/null || true
    done
    ;;
  post)
    modprobe brcmfmac
    ;;
esac'
    if [[ -f "$WIFI_HOOK" ]] && [[ "$(cat "$WIFI_HOOK")" == "$hook" ]]; then
        ok "$WIFI_HOOK already correct"
    else
        printf '%s\n' "$hook" | sudo tee "$WIFI_HOOK" >/dev/null
        ok "wrote $WIFI_HOOK"
    fi
    sudo chmod 755 "$WIFI_HOOK"
    ok "Active from the next suspend; Wi-Fi reconnects a few seconds after wake"
}

# ---------- FaceTime HD camera ----------
# Reverse-engineered facetimehd driver (DKMS) + Apple's camera firmware and the
# 12-inch MacBook's sensor calibration file (1675_01XX.dat), taken from the
# macOS 10.12.6 update (~18 MB downloaded from Apple, checksums verified).
# The 12-inch MacBook needs firmware 5.60.0; the older 1.43.0 cannot see its sensor.
FTHD_URL="https://github.com/patjak/facetimehd.git"
FTHD_COMMIT="4159eef064e4170cbd94fd6c633cbd04bf589c4d"      # master, 20 Nov 2026
FTHD_VERSION="0.7.2-git4159eef"
FTHD_FW_URL="https://github.com/patjak/facetimehd-firmware.git"
FTHD_FW_COMMIT="961774dc3bbcb77c5b1ed257b179fb37d0d9534e"   # master, 6 Nov 2026
FTHD_FW_DIR=/usr/lib/firmware/facetimehd
CAMERA_HOOK=/usr/lib/systemd/system-sleep/91-facetimehd

# Write a root-owned file only when its content differs
put_root_file() {
    local path="$1" mode="$2" content="$3"
    if [[ -f "$path" ]] && [[ "$(sudo cat "$path")" == "$content" ]]; then
        ok "$path already correct"
        return
    fi
    sudo mkdir -p "$(dirname "$path")"
    printf '%s\n' "$content" | sudo tee "$path" >/dev/null
    sudo chmod "$mode" "$path"
    ok "wrote $path"
}

setup_camera() {
    info "FaceTime HD camera"
    sudo $APT install -y git make curl xz-utils cpio dkms v4l-utils "linux-headers-$KERNEL"
    mkdir -p "$WORK_DIR"

    # 1. Firmware + sensor calibration file
    if [[ -f "$FTHD_FW_DIR/firmware.bin" && -f "$FTHD_FW_DIR/1675_01XX.dat" ]]; then
        ok "Camera firmware and 12-inch calibration file already installed"
    else
        local fw="$WORK_DIR/facetimehd-firmware"
        [[ -d "$fw/.git" ]] || git clone --quiet "$FTHD_FW_URL" "$fw"
        git -C "$fw" fetch --quiet origin
        git -C "$fw" checkout --quiet "$FTHD_FW_COMMIT"
        make -C "$fw" clean >/dev/null
        make -C "$fw" || die "Firmware download/extraction failed (needs Internet access to updates.cdn-apple.com)"
        sudo make -C "$fw" install
        [[ -f "$FTHD_FW_DIR/1675_01XX.dat" ]] || die "Calibration file 1675_01XX.dat missing after install"
        ok "Firmware 5.60.0 and sensor calibration files installed in $FTHD_FW_DIR"
    fi

    # 2. Driver via DKMS (rebuilds itself on kernel updates)
    local src="/usr/src/facetimehd-$FTHD_VERSION"
    if dkms status -k "$KERNEL" "facetimehd/$FTHD_VERSION" 2>/dev/null | grep -q installed; then
        ok "facetimehd $FTHD_VERSION already installed for $KERNEL"
    else
        if [[ ! -f "$src/dkms.conf" ]]; then
            local tmp
            tmp="$(mktemp -d)"
            git clone --quiet "$FTHD_URL" "$tmp/facetimehd"
            git -C "$tmp/facetimehd" checkout --quiet "$FTHD_COMMIT"
            rm -rf "$tmp/facetimehd/.git"
            sudo mkdir -p "$src"
            sudo cp -r "$tmp/facetimehd/." "$src/"
            rm -rf "$tmp"
            # Upstream's dkms.conf still says 0.7.0.1; label it with the pinned commit
            sudo sed -i "s/^PACKAGE_VERSION=.*/PACKAGE_VERSION=$FTHD_VERSION/" "$src/dkms.conf"
        fi
        sudo dkms install "facetimehd/$FTHD_VERSION" -k "$KERNEL" \
            || die "facetimehd build failed; see /var/lib/dkms/facetimehd/$FTHD_VERSION/build/make.log"
        ok "facetimehd $FTHD_VERSION installed (DKMS rebuilds it on kernel updates)"
    fi

    # 3. Keep the unrelated bdc_pci module off the camera, load facetimehd at boot
    put_root_file /etc/modprobe.d/facetimehd.conf 644 \
'# Installed by the MacBook 12 setup script: bdc_pci can claim the camera before facetimehd
blacklist bdc_pci'
    put_root_file /etc/modules-load.d/facetimehd.conf 644 'facetimehd'

    # 4. Unload the camera during sleep, like the Wi-Fi (a busy camera stays loaded)
    put_root_file "$CAMERA_HOOK" 755 \
'#!/bin/sh
# Installed by the MacBook 12 setup script: unload the FaceTime HD driver before
# sleep and reload it after wake. Fails harmlessly if an app still uses the camera.
case "$1" in
  pre)  modprobe -r facetimehd 2>/dev/null || true ;;
  post) modprobe facetimehd 2>/dev/null || true ;;
esac'

    # 5. Load it now (safe to load live, unlike the audio driver)
    sudo modprobe -r bdc_pci 2>/dev/null || true
    if sudo modprobe facetimehd; then
        sleep 2
        if v4l2-ctl --list-devices 2>/dev/null | grep -qi facetime; then
            ok "Camera ready: $(v4l2-ctl --list-devices 2>/dev/null | grep -iA1 facetime | tail -1 | xargs)"
            echo "    Test it with guvcview (sudo apt install guvcview) or, on GNOME, Snapshot"
        else
            warn "Driver loaded but no camera device yet; reboot and check: v4l2-ctl --list-devices"
        fi
    else
        warn "facetimehd did not load; check: sudo dmesg | grep -i facetimehd"
    fi
}

camera_status() {
    local dev
    dev="$(v4l2-ctl --list-devices 2>/dev/null | grep -iA1 facetime | tail -1 | xargs || true)"
    echo "    Camera:           facetimehd [$(cat /sys/module/facetimehd/initstate 2>/dev/null || echo 'not loaded')]${dev:+ on $dev}; firmware $([[ -f "$FTHD_FW_DIR/1675_01XX.dat" ]] && echo 'and 12-inch calibration present' || echo 'NOT installed')"
}

# ---------- keyboard backlight during sleep ----------
# applespi does not switch the keyboard backlight off for s2idle, so it stays lit
# all night and makes the Mac look awake. Save, switch off, restore on wake.
# (Kept for deep sleep too: harmless, and needed if SLEEP_MODE is set to s2idle.)
#
# Backlight keys: UPower (which Cinnamon and GNOME use for the keyboard light) can
# start before applespi creates spi::kbd_backlight, and then never sees it, so
# F5/F6 do nothing useful (seen on LMDE and Debian, 23 Nov 2026). A udev rule
# restarts UPower once the backlight exists.
KBD_HOOK=/usr/lib/systemd/system-sleep/92-kbd-backlight
KBD_UDEV_RULE=/etc/udev/rules.d/80-macbook12-kbd-backlight.rules
setup_kbd_backlight() {
    info "Keyboard backlight: off during sleep, F5/F6 keys"
    put_root_file "$KBD_HOOK" 755 \
'#!/bin/sh
# Installed by the MacBook 12 setup script.
# Keyboard backlight off during sleep, previous brightness restored on wake.
state=/run/macbook12-kbd-backlight
case "$1" in
  pre)
    for led in /sys/class/leds/*kbd_backlight*; do
      [ -w "$led/brightness" ] || continue
      cat "$led/brightness" > "$state.${led##*/}"
      echo 0 > "$led/brightness"
    done ;;
  post)
    for f in "$state".*; do
      [ -f "$f" ] || continue
      led="/sys/class/leds/${f#"$state".}"
      [ -w "$led/brightness" ] && cat "$f" > "$led/brightness"
      rm -f "$f"
    done ;;
esac'

    put_root_file "$KBD_UDEV_RULE" 644 \
'# Installed by the MacBook 12 setup script: UPower can start before the keyboard
# backlight exists and then never sees it (F5/F6 do nothing). Restart it once the
# backlight appears; try-restart does nothing if UPower is not running yet.
ACTION=="add", SUBSYSTEM=="leds", KERNEL=="*kbd_backlight", RUN+="/usr/bin/systemctl --no-block try-restart upower.service"'
    sudo udevadm control --reload
    if ! kbd_upower_max >/dev/null; then
        sudo systemctl try-restart upower.service
        sleep 2
    fi
    if kbd_upower_max >/dev/null; then
        ok "UPower sees the keyboard backlight (max $(kbd_upower_max)); F5/F6 control it"
    else
        warn "UPower still does not see the keyboard backlight; check: ls /sys/class/leds/"
    fi
}

# Maximum keyboard brightness as UPower reports it; fails if UPower has no keyboard backlight
kbd_upower_max() {
    busctl call org.freedesktop.UPower /org/freedesktop/UPower/KbdBacklight \
        org.freedesktop.UPower.KbdBacklight GetMaxBrightness 2>/dev/null | awk '$2 > 0 {print $2; f=1} END {exit !f}'
}

# ---------- status ----------
# Which driver is running: the patched one is built outside the kernel tree, so
# the kernel marks it with taint "O"; the stock driver has no taint
module_origin() {
    local m="$1" file
    file="$(modinfo -n "$m" 2>/dev/null || echo 'not in module index: run sudo depmod -a')"
    if [[ ! -d "/sys/module/$m" ]]; then
        echo "$file [not loaded]"
    elif [[ "$(cat "/sys/module/$m/taint" 2>/dev/null)" == *O* ]]; then
        echo "$file [patched driver running]"
    else
        echo "$file [STOCK driver running: shut down fully and power on]"
    fi
}

# Compares version numbers only; downloads and changes nothing else.
# Exit code: 0 = up to date, 10 = newer version available, 1 = could not check
check_update() {
    info "Checking for a newer version"
    local text latest
    if command -v curl >/dev/null; then
        text="$(curl -fsSL --max-time 15 "$UPDATE_URL" 2>/dev/null)" || text=""
    else
        text="$(wget -qO- --timeout=15 --tries=1 "$UPDATE_URL" 2>/dev/null)" || text=""
    fi
    if [[ "$text" != '#!'* ]]; then
        warn "Could not reach GitHub; check the internet connection and try again"
        return 1
    fi
    latest="$(sed -n 's/^VERSION="\([0-9][0-9.]*\)"$/\1/p' <<<"$text")"
    if [[ "$latest" == *$'\n'* ]]; then
        warn "Could not read the version number on GitHub; see $PROJECT_URL"
        return 1
    elif [[ -z "$latest" ]]; then
        ok "Version $VERSION is newer than the one on GitHub, which has no version number yet"
    elif [[ "$latest" == "$VERSION" ]]; then
        ok "Version $VERSION is the latest"
    elif [[ "$(printf '%s\n' "$latest" "$VERSION" | sort -V | tail -1)" == "$VERSION" ]]; then
        ok "Version $VERSION is newer than the one on GitHub ($latest)"
    else
        warn "Version $latest is available; you have $VERSION"
        if [[ -d "$SCRIPT_DIR/.git" ]]; then
            echo "    To update:        git -C $(printf '%q' "$SCRIPT_DIR") pull"
        else
            echo "    To update:        download it from $PROJECT_URL and replace this folder"
        fi
        echo "    What changed:     $PROJECT_URL/commits/main"
        return 10
    fi
}

show_status() {
    info "Status"
    echo "    Script version:   $VERSION"
    echo "    Model:            $(cat /sys/class/dmi/id/product_name 2>/dev/null)"
    echo "    OS:               $(os_field PRETTY_NAME) (Debian $(cat /etc/debian_version 2>/dev/null))"
    echo "    Session:          ${XDG_CURRENT_DESKTOP:-?} on ${XDG_SESSION_TYPE:-?}"
    echo "    Kernel:           $KERNEL"
    echo "    Downloads:        $WORK_DIR"
    echo "  Drivers & hardware"
    echo "    Sleep modes:      $(cat /sys/power/mem_sleep 2>/dev/null)"
    if [[ "$OS" == mint ]]; then
        echo "    Sleep setting:    $(grep -s '^MemorySleepMode=' /etc/systemd/sleep.conf.d/80-macbook12.conf || echo 'not set by this script')"
        echo "    SSD noacpi:       $(cat /sys/module/nvme/parameters/noacpi 2>/dev/null || echo '?') (Y = workaround on)"
        echo "    Panel self-refresh: $(grep -qs '^options i915 enable_psr=0' /etc/modprobe.d/80-macbook12-suspend.conf && echo 'set to off (after a reboot)' || echo 'default (workaround not installed)')"
    fi
    if [[ "$OS" != debian ]]; then
        echo "    Lid-open sleep:   $([[ -x "$LID_HOOK" ]] && echo 'lid sensor fix installed' || echo 'fix NOT installed (run: suspend)')"
    fi
    if [[ "$OS" != mint ]]; then
        local p
        for p in "mem_sleep_default=$SLEEP_MODE" i915.enable_psr=0 nvme.noacpi=1; do
            if grep -qw -- "$p" /proc/cmdline; then echo "    Boot param:       $p (active)"; else echo "    Boot param:       $p (MISSING)"; fi
        done
    fi
    local dev
    for dev in /sys/bus/pci/devices/*; do
        if [[ "$(cat "$dev/vendor" 2>/dev/null)" == "0x106b" && "$(cat "$dev/device" 2>/dev/null)" == "0x2003" ]]; then
            echo "    SSD d3cold:       $(cat "$dev/d3cold_allowed" 2>/dev/null) (0 = workaround on)"
        fi
    done
    echo "    Audio module:     $(module_origin "$AUDIO_MODULE")"
    echo "    Bluetooth module: $(module_origin hci_uart)"
    camera_status
    echo "    Bluetooth:        $(bluetoothctl show 2>/dev/null | awk '/Powered:/{print "Powered " $2; f=1} END{if(!f) print "no controller"}')"
    echo "    applesmc-next:    $(dkms status -k "$KERNEL" applesmc-next 2>/dev/null | head -1)"
    if [[ -e "$BAT/charge_control_end_threshold" ]]; then
        echo "    Charge limit:     $(cat "$BAT/charge_control_end_threshold")%"
    else
        echo "    Charge limit:     not available (applesmc-next not loaded)"
    fi
    if [[ -e "$BAT/capacity" ]]; then
        echo "    Battery:          $(cat "$BAT/capacity")% ($(cat "$BAT/status"))"
    else
        echo "    Battery:          NOT FOUND (battery driver: $(modinfo -n sbs 2>/dev/null || echo none))"
    fi
    echo "    Wi-Fi:            $(nmcli -t -f IN-USE,SSID,FREQ dev wifi 2>/dev/null | awk -F: '$1=="*"{print $2 " @ " $3}')"
    echo "    Wi-Fi sleep fix:  $([[ -x "$WIFI_HOOK" ]] && echo installed || echo 'not installed')"
    echo "    Kbd light fix:    $([[ -x "$KBD_HOOK" ]] && echo installed || echo 'not installed') (sleep), $([[ -f "$KBD_UDEV_RULE" ]] && echo installed || echo 'not installed') (keys)"
    if kbd_upower_max >/dev/null; then
        echo "    Kbd light keys:   UPower sees the backlight (max $(kbd_upower_max))"
    else
        echo "    Kbd light keys:   UPower does NOT see the backlight; fix now: sudo systemctl restart upower"
    fi
    echo "    Sleep blockers:   $(systemd-inhibit --list --no-pager --no-legend 2>/dev/null | awk '$NF=="block" && $0 ~ /sleep/ {print $5}' | sort -u | tr '\n' ' ')"
    echo "  Utilities"
    if [[ -x "$TRACKPAD_TOOL" ]]; then
        echo "    Trackpad curve:   $("$TRACKPAD_TOOL" status 2>/dev/null | awk -F':  *' '/^Active/{a=$2} /^Settings/{s=$2} END{sub(/  \[.*/, "", s); print a " (" s ")"}')"
    elif [[ -x "$HOME/.local/bin/trackpad-curve" ]]; then
        echo "    Trackpad curve:   Trackpad Curve app installed (GNOME)"
    else
        echo "    Trackpad curve:   not installed"
    fi
    if systemctl is-enabled --quiet macbook-keylight.service 2>/dev/null; then
        echo "    Kbd light timeout: $(systemctl is-active macbook-keylight.service 2>/dev/null), $("$KEYLIGHT_TOOL" status 2>/dev/null | awk '/^Timeout/{print "off after " $2 " s" ($2 == 0 ? " (never)" : "")}')"
    else
        echo "    Kbd light timeout: not installed"
    fi
    echo "    Boot menu theme:  $(dpkg-query -W -f '${Package} ${Version}' "$GRUB_THEME_PKG" 2>/dev/null || echo 'not installed')"
    if dpkg -s slick-greeter >/dev/null 2>&1; then
        echo "    Login window:     HiDPI $(grep -qs '^enable-hidpi=on' "$LOGIN_CONF" && echo on || echo 'not set')"
    fi
}

# ---------- main ----------
hardware() {
    preflight; install_packages
    setup_suspend; setup_wifi_sleep; setup_kbd_backlight; setup_battery "${1:-}"
    setup_audio; setup_bluetooth; setup_camera
}
utils() {
    preflight
    setup_trackpad; setup_keyidle; setup_grub_theme
}
next_steps() {
    info "Done"
    cat <<EOF
    Next:
    1. Save your work, SHUT DOWN fully (not restart), then power on.
    2. First time only: turn the volume right down before playing anything, then check the
       speakers at about 5% (see $REPO_DIR/docs/audio.md).
    3. Check everything:         $0 status
    After every kernel update:  $0 rebuild
EOF
    if [[ "$OS" == debian ]] && in_gnome_wayland; then echo '    On GNOME: open "Trackpad Curve" to tune the trackpad.'; fi
}
usage_error() {
    die "Unknown command '$1'. Use: hardware | utils | suspend | keylight | battery [N] | audio | bluetooth | camera | trackpad | keyidle | grubtheme | rebuild | status | check-update | version (several steps at once are fine)"
}

[[ $# -gt 0 ]] || set -- all
case "$1" in
    -h|--help|help) awk 'NR>1 && /^# SPDX/ {next} NR>1 && /^#/ {sub(/^# ?/, ""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
    status)         show_status; exit 0 ;;
    version|--version) echo "$VERSION"; exit 0 ;;
    check-update)   check_update && exit 0 || exit $? ;;
    all)            hardware ""; utils; next_steps; exit 0 ;;
    battery)
        # "battery" or "battery 80" alone; together with other steps it is handled below
        if [[ $# -eq 1 || ( $# -eq 2 && "$2" =~ ^[0-9]+$ ) ]]; then
            preflight; setup_battery "${2:-}"; exit 0
        fi ;;
esac

# One or more single steps or groups, e.g.: ./macbook-setup.sh audio camera
checked=""
for cmd in "$@"; do
    case "$cmd" in
        hardware|utils|suspend|wifi|keylight|battery|audio|bluetooth|camera|trackpad|keyidle|grubtheme|rebuild) ;;
        *) usage_error "$cmd" ;;
    esac
done
for cmd in "$@"; do
    case "$cmd" in
        hardware)  hardware ""; continue ;;
        utils)     utils; continue ;;
    esac
    [[ -n "$checked" ]] || { preflight; checked=1; }
    case "$cmd" in
        suspend)   setup_suspend; setup_wifi_sleep ;;
        wifi)      setup_wifi_sleep ;;
        keylight)  setup_kbd_backlight ;;
        battery)   install_packages; setup_battery ;;
        audio)     install_packages; setup_audio ;;
        bluetooth) install_packages; setup_bluetooth ;;
        camera)    setup_camera ;;
        trackpad)  setup_trackpad ;;
        keyidle)   setup_keyidle ;;
        grubtheme) setup_grub_theme ;;
        rebuild)   install_packages; setup_audio; setup_bluetooth
                   info "Rebuilt for $KERNEL. Shut down fully, then power on." ;;
    esac
done
case " $* " in *" hardware "*) next_steps ;; esac
