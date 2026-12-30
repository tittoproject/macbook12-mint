# MacBook 12" (2017) — Linux setup

Nov 22, 2026 · @Gabriele Tittonel

## System info

A 2017 12-inch MacBook (MacBook10,1) running LMDE 7 "Gigi" (Debian 13 base) with Debian's 6.12 kernel, as reported by `inxi` on 17 Nov 2026. Debian 13 with GNOME uses the same kernel and the same fixes.

| Component | Details |
| --- | --- |
| Model | Apple MacBook10,1 (12-inch, 2017), board Mac-EE2EBD4B90B839A8 |
| Firmware | Apple UEFI 529.140.2.0.0 (23 Jun 2024) |
| CPU | Intel Core m3-7Y32, 2 cores / 4 threads, 0.4–3.0 GHz, fanless |
| Memory | 16 GB LPDDR3 |
| Graphics | Intel HD Graphics 615, i915 driver, Mesa 25.0.7 (OpenGL 4.6, Vulkan 1.4) |
| Display | 12" Apple Color LCD, 2304×1440 @ 60 Hz |
| Storage | Apple SSD AP0256J, 233.76 GiB NVMe |
| Wi-Fi | Broadcom BCM4350 802.11ac, brcmfmac driver |
| Bluetooth | Broadcom BCM4350C0 (UART), hci\_uart driver |
| Audio | Intel Sunrise Point-LP HDA, Cirrus CS4208 codec, PipeWire 1.4.2 + WirePlumber |
| Camera | Broadcom 720p FaceTime HD (14e4:1570), facetimehd driver |
| Battery | bq20z451, 34.0 / 42.2 Wh (80.6% health), 140 cycles |
| Kernel | 6.12.117+deb13-amd64 (GCC 14.2.0) |
| Suspend | LMDE: deep sleep (S3, suspend to RAM). Debian 13: s2idle (deep sleep returns at once, see Suspend). Hibernation disabled |

## Overview

| Group | Feature | Status | How | Script step |
| --- | --- | --- | --- | --- |
| Drivers & hardware | Keyboard and trackpad | Works | Stock kernel driver (applespi) | — |
| Drivers & hardware | Wi-Fi 5 GHz | Works | Stock brcmfmac driver | — |
| Drivers & hardware | Suspend and lid close | Works: deep sleep (S3) on LMDE, s2idle on Debian 13 | Udev rule, boot parameters, logind setting, Wi-Fi sleep hook | `suspend` |
| Drivers & hardware | Keyboard backlight (sleep, F5/F6 keys) | Works (F5/F6 confirmed after reboots, 2 Dec 2026) | Sleep hook; udev rule restarting UPower once the backlight exists | `keylight` |
| Drivers & hardware | Battery charge limit | Works | applesmc-next (DKMS) | `battery` |
| Drivers & hardware | Speakers and headphone jack | Works | Patched Cirrus driver (fanks/macbook12-linux) | `audio` |
| Drivers & hardware | Built-in microphone | Works (3 Dec 2026) | Cirrus codec, tested with the patched audio driver installed | `audio` |
| Drivers & hardware | Bluetooth | Works | Patched hci\_uart driver (fanks/macbook12-linux) | `bluetooth` |
| Drivers & hardware | FaceTime HD camera | Works (22 Nov 2026) | facetimehd driver (DKMS) + Apple firmware | `camera` |
| Drivers & hardware | Display scaling | Works | Fractional scaling in Cinnamon or GNOME | — |
| Utilities | Trackpad curve | Works on Cinnamon; GNOME: repo app | `macbook-trackpad` via xinput (X11); Trackpad Curve app (GNOME/Wayland) | `trackpad` |
| Utilities | Keyboard light timeout | Works (2 Dec 2026) | `macbook-keylight` service: fades the light out after inactivity, back at the first key | `keyidle` |
| Utilities | Boot menu theme and login window | Works (2–3 Dec 2026) | Linux Mint GRUB theme, large-text version; HiDPI login window | `grubtheme` |

## Linux Mint 27

Added 30 Dec 2026. Mint 27 "Adrien" is based on Ubuntu 26.04 and runs Ubuntu's 7.0 kernel. On this Mac the stock kernel has the same two problems as Debian's: silent speakers, and Bluetooth stopping with `command 0xfc18 tx timeout` / `Reset failed (-110)`.

**Status (30 Dec 2026, 7.0.0-56-generic):** sound, Bluetooth, the camera and deep sleep on lid close work (8 minutes asleep, clean wake). Sleep started with the lid open also holds with the script's lid sensor fix, see Known issues (one short check: 21 seconds, until woken with the power button; without the fix it was about 3). The charge limit can be set and reads back as 80%. Still to be checked: that charging stops at 80%, the battery drain in deep sleep, and the Mac-like trackpad curve in Mint 27's X11 session. The measurements elsewhere in this guide are from LMDE and Debian.

| Part | LMDE 7 / Debian 13 | Mint 27 |
| --- | --- | --- |
| Speaker driver | `snd_hda_codec_cirrus`, built by fanks/macbook12-linux | `snd_hda_codec_cs420x` (the Cirrus driver was split up in kernel 6.17), sources from leifliddy/macbook12-audio-driver, pinned |
| Speaker output | Stereo | 4 channels, with WirePlumber mixing stereo onto all speakers; fixed at 44.1 kHz because the amplifier distorts at 48 kHz |
| Driver builder | fanks' scripts with two local patches | `macbook-kernel-mint.py`: fanks' install and rollback code (pinned by checksum) with Mint's kernel source and GCC 15 |
| Sleep and graphics settings | Boot parameters through GRUB | `/etc/systemd/sleep.conf.d/80-macbook12.conf` and `/etc/modprobe.d/80-macbook12-suspend.conf` |
| Trackpad curve | X11, or GNOME on Wayland | X11 only: pick the session *Cinnamon*, not *Cinnamon (Wayland)*. On Wayland the window sets pointer speed, scrolling and tapping |
| Battery charge limit | applesmc-next 0.1.6 | A pinned newer version (upstream pull request 23), see below |
| Camera driver | DKMS | The same version, also through DKMS |

**Exact kernel source.** Ubuntu changes private audio structures without changing the version number. A driver built from a nearly matching source loads, then crashes the kernel, and upstream saw exactly that on a MacBook10,1. The builder downloads the `linux-source-7.0.0` package (about 194 MB) in the same version as the installed kernel headers, and stops if it is not available. For the same reason the speaker driver is not built through DKMS: run `rebuild` after a kernel update.

**Battery driver crash with applesmc-next 0.1.6.** That version replaces the kernel's battery driver (`sbs`) with its own older copy. Kernel 7.0 changed how that driver finds its hardware, so the copy crashes at startup (`acpi_smbus_unregister_callback`, NULL pointer) and the battery disappears from the desktop. It compiles without errors, so only a restart shows it (seen here on 30 Dec 2026; upstream issues 14 and 21). On Mint 27 the `battery` step removes 0.1.6 and installs a version that keeps the kernel's own battery driver. Restart afterwards, then run `./macbook-setup.sh battery 80` to set the limit.

**Remove a driver**, for example when sound misbehaves (use `bluetooth` instead of `audio` for Bluetooth), then shut down and power on:

```
sudo python3 macbook-kernel-mint.py /usr/local/src/macbook/macbook12-linux/scripts/lib/kernel.py audio rollback --update-initramfs
```

**Next to another Linux.** When Mint 27 shares the Mac with another system such as LMDE, the boot menu usually belongs to that system and Mint has no `/boot/grub/grub.cfg`. Settings in Mint's `/etc/default/grub.d` then do nothing, which is why the script uses the two files above. Do not run `update-grub` on Mint in that case: the other system would copy Mint's menu entries for one specific kernel, and they stop working once that kernel is removed.

## Removing macOS completely

Linux replaces macOS entirely; macOS can come back at any time through Internet Recovery (Option + Cmd + R at power-on).

1. **Before wiping** (only if macOS still runs): copy your files, turn off Find My Mac, sign out of iCloud, Messages and FaceTime, and deauthorize the Music app, so the Mac leaves your Apple account cleanly.
2. **Wipe and install:** hold Option at power-on, pick the USB stick's **EFI Boot**, and let the Linux installer use the whole disk (or partition it as you like). This removes macOS, its EFI files and any OpenCore install in one go.
3. **Fallback boot file:** after an NVRAM reset the Mac only looks for `EFI/BOOT/BOOTX64.EFI`, so make sure it exists on the Linux EFI partition: `ls /boot/efi/EFI/BOOT/`. Both LMDE and Debian keep their own boot files in `EFI/debian`. If Debian's installer asks about "Force GRUB installation to the EFI removable media path", say yes. Otherwise let GRUB install the fallback copy itself with `--force-extra-removable`, and tell the GRUB package to keep doing so on every update, so the file is always there and always current:

```
sudo grub-install --target=x86_64-efi --efi-directory=/boot/efi --force-extra-removable
echo "grub-efi-amd64 grub2/force_efi_extra_removable boolean true" | sudo debconf-set-selections
ls /boot/efi/EFI/BOOT/      # should now list BOOTX64.EFI
```

A file copied by hand (`cp /boot/efi/EFI/debian/grubx64.efi /boot/efi/EFI/BOOT/BOOTX64.EFI`) also works, but it is not refreshed when GRUB is updated.

4. **Reset the NVRAM — important.** Shut down, then power on holding **Option + Cmd + P + R** for about 20 seconds, until the second startup chime. This clears everything macOS and OpenCore Legacy Patcher left in the Mac's firmware memory: boot arguments, SIP settings, the old startup disk and boot entries pointing to files that no longer exist. Leftovers can slow down booting, show a folder with a question mark, or make the Mac try to start the deleted system.
5. **Make Linux the default:** hold Option at power-on, select the Linux **EFI Boot**, hold Ctrl and press Enter.

Keep the startup chime on (do not set the `StartupMute` NVRAM variable): the firmware seems to set up the speakers while playing it.

## Drivers and hardware

The fixes come from the [fanks/macbook12-linux](https://github.com/fanks/macbook12-linux) guides for Debian 13, [applesmc-next](https://github.com/c---/applesmc-next) and [facetimehd](https://github.com/patjak/facetimehd). The setup script applies all of them (group **Drivers & hardware**); this section explains what they do.

### Suspend and lid close

Three configuration files, with the values the guide tested, except the sleep mode (see below):

| File | Setting |
| --- | --- |
| /etc/udev/rules.d/80-macbook12-nvme.rules | Keeps the Apple SSD (106b:2003) out of D3cold: `d3cold_allowed=0` |
| /etc/default/grub.d/80-macbook12-suspend.cfg | Boot parameters `mem_sleep_default=deep` (LMDE) or `s2idle` (Debian 13), `i915.enable_psr=0 nvme.noacpi=1`, then `update-grub` |
| /etc/systemd/logind.conf.d/80-macbook12-lid.conf | Lid close suspends on battery and on mains; ignored when docked |

Check: `cat /sys/power/mem_sleep` shows `s2idle [deep]` on LMDE and `[s2idle] deep` on Debian 13.

**Deep sleep instead of s2idle.** The guide uses s2idle, but on this Mac the chip never reaches its deep idle state (S0ix) there: `/sys/kernel/debug/pmc_core/slp_s0_residency_usec` stays at 0. Deep sleep (S3) powers off everything except the memory. Measured on battery on 22 Nov 2026:

| Mode | Drain | Power | Full battery lasts |
| --- | --- | --- | --- |
| s2idle (before the keyboard-backlight fix) | 5.6% per hour | ≈1.9 W | ≈18 h |
| s2idle | 4.9% per hour | ≈1.7 W | ≈20 h |
| Deep sleep (S3) | ≈2.5% per hour | ≈0.85 W | ≈40 h |

Tested in deep sleep: the SSD, Wi-Fi, keyboard and trackpad all work after waking, and opening the lid wakes the Mac. Keys and the trackpad do not wake it from deep sleep (they are powered off); use the lid or the power button. To go back to s2idle, set `SLEEP_MODE="s2idle"` in the setup script and run `./macbook-setup.sh suspend`, or try it until the next reboot with `echo s2idle | sudo tee /sys/power/mem_sleep`.

**Debian 13 + GNOME: deep sleep does not hold (22 Nov 2026, evening).** The kernel enters S3 (`ACPI: PM: Preparing to enter system sleep state S3`) and is back about 15 ms later (`Low-level resume complete`), then the screen returns after 1–2 seconds. `suspend_stats` counts each try as a success, so nothing failed to suspend: the firmware returns at once. Still the same with all ACPI wake sources off (`/proc/acpi/wakeup`: RP01, RP09, RP10, ARPT, SPIT, LID0), with Wi-Fi and Bluetooth unloaded, with GPE 0x17 disabled, and with the SSD `d3cold` fix active. GPE 0x07 is the embedded controller and must stay enabled. The setup script therefore defaults to s2idle on Debian and deep on LMDE; override for one run with `SLEEP_MODE=deep ./macbook-setup.sh suspend`. On LMDE deep sleep holds, also with the camera driver loaded (tested 22–25 Nov 2026). Still to check on Debian: whether the camera driver (not yet installed during these tests) changes the result.

Quick deep-sleep test, until the next reboot: `echo deep | sudo tee /sys/power/mem_sleep && systemctl suspend -i`, wake after 30 s, then `sudo journalctl -b -k | grep -E 'PM: suspend|Waking up from' | tail -4`. Entry and exit a second apart means it bounced.

In s2idle on Debian the processor reaches package C10, but the chipset never asserts SLP_S0 (`slp_s0_residency_usec` stays 0). Tested without effect, one 60-second `rtcwake -m freeze` nap each: Wi-Fi unloaded, Bluetooth unloaded, SSD LTR ignored (`pmc_core/ltr_ignore` 8).

### Wi-Fi during sleep

The Broadcom Wi-Fi (`brcmfmac`) sometimes times out entering its sleep state ("Timeout on response for entering D3 substate", error -5), and the kernel then cancels the whole suspend: the screen goes black and the login screen returns after 1–2 seconds. It blocks both s2idle and deep sleep, so the hook is needed in either mode.

Fix: a sleep hook unloads the Wi-Fi driver before sleep and reloads it on wake. Wi-Fi reconnects a few seconds after opening the lid.

```
/usr/lib/systemd/system-sleep/90-brcmfmac
  pre  → modprobe -r brcmfmac_wcc brcmfmac_bca brcmfmac_cyw brcmfmac
  post → modprobe brcmfmac
```

Check after a sleep: `sudo journalctl -b -k | grep -E 'PM: suspend|failed to suspend'` shows entry and exit with no "failed to suspend". The `txcap_blob` / `clm_blob` messages on reload are normal for this chip.

### Keyboard backlight during sleep

The keyboard (`applespi` driver) keeps its backlight on during s2idle sleep, so the Mac looks awake with the lid open and wastes power all night. Found on 22 Nov 2026. In deep sleep the keyboard is powered off anyway; the hook stays as a safeguard and for s2idle.

Fix: a sleep hook saves the backlight brightness, switches it off before sleep and restores it on wake.

```
/usr/lib/systemd/system-sleep/92-kbd-backlight
  pre  → save /sys/class/leds/*kbd_backlight*/brightness, then set 0
  post → restore the saved brightness
```

Check: the keyboard goes dark when the Mac sleeps and lights up at the same level on wake.

### Keyboard backlight keys (F5/F6)

F1/F2 set the screen brightness and F5/F6 the keyboard backlight. Seen on LMDE and Debian on 23 Nov 2026: F5/F6 changed the screen brightness too, then started working by themselves a while later. The keyboard driver maps F5/F6 to the keyboard-light keys, so the likely cause is timing at startup. With the fix below in place, F5/F6 work straight after every login (confirmed on LMDE, 2 Dec 2026). UPower, which Cinnamon and GNOME use to control the keyboard light, can start before the keyboard driver creates `spi::kbd_backlight`, and then does not see it.

Fix: a udev rule restarts UPower as soon as the keyboard backlight appears.

```
/etc/udev/rules.d/80-macbook12-kbd-backlight.rules
  leds device *kbd_backlight added → systemctl --no-block try-restart upower.service
```

Check: `./macbook-setup.sh status` shows "UPower sees the backlight". If it says it does not, `sudo systemctl restart upower` fixes it at once, and the rule needs another look.

### Battery charge limit

applesmc-next 0.1.6 is installed through DKMS, so it rebuilds itself on kernel updates. Its `dkms.conf` ships with placeholders that must be filled in (`applesmc-next` and the version) before `dkms install`. The limit is stored in the Mac's SMC, so it survives reboots and reinstalls: `/sys/class/power_supply/BAT0/charge_control_end_threshold`. Default in the scripts: 80 (Linux stops at or just below the set value).

### Speakers, headphones and Bluetooth

The guide scripts build replacement modules (Cirrus codec for audio, hci\_uart for Bluetooth) from Debian's exact kernel source. The patched audio driver drives both the speakers and the headphone jack. The built-in microphone works too (tested 3 Dec 2026 with `arecord` and in the Sound settings); a headset microphone on the jack has not been tested. Two patches to `scripts/lib/kernel.py` let the scripts run here; they are kept on a local `local-fixes` branch:

- **Distro check:** accept any system whose `/etc/debian_version` starts with 13 (LMDE 7 as well as Debian 13), instead of requiring `ID=debian`.
- **Secure Boot check:** treat `mokutil` failing with "This system doesn't support Secure Boot" as Secure Boot off. The 2017 MacBook has no Secure Boot.

Audio install: build as the user into a new folder, dry run, then install with the volume muted at about 5%. The first boot after installing is in text mode (`systemd.unit=multi-user.target` added at the GRUB prompt) to check the driver and play a test sound at 5% volume. Bluetooth: build, install, then shut down fully and power on.

The repository, the driver builds and the camera firmware download live in `/usr/local/src/macbook`, owned by the normal user because the builds refuse to run as root. `/usr/local/src` is the standard place for software built locally. Each install keeps its own copy. Keep the repository: `rebuild` and the rollback scripts need it after every kernel update. The build folders (`macbook12-audio-<kernel>`, `macbook12-bluetooth-<kernel>`) are only useful until the next kernel update; a new build reuses the kernel source package from an earlier one for the same kernel.

Never unload or reload the audio driver while running (`rmmod`, `modprobe -r`): the guide reports a kernel crash when doing so.

### FaceTime HD camera

The camera is a PCIe device with no driver in the kernel. Three parts make it work:

| Part | What | Where |
| --- | --- | --- |
| Driver | Reverse-engineered `facetimehd`, built through DKMS so it rebuilds on kernel updates | /usr/src/facetimehd-0.7.2-git4159eef |
| Firmware | Apple's camera firmware 5.60.0, from the macOS 10.12.6 update | /usr/lib/firmware/facetimehd/firmware.bin |
| Calibration | Sensor calibration ("set") files; the 12-inch MacBook uses `1675_01XX.dat` | /usr/lib/firmware/facetimehd/ |

The firmware tool downloads only the camera parts of Apple's update (about 18 MB instead of 1.9 GB) and checks them against known checksums. The 12-inch MacBook needs firmware 5.60.0: the older 1.43.0 that many guides still use cannot detect its sensor. Support for this model landed in the driver in Aug–Oct 2026, so the scripts pin current commits of both projects.

The scripts also blacklist `bdc_pci` (it can claim the camera first), load `facetimehd` at boot, and add a sleep hook like the Wi-Fi one (`/usr/lib/systemd/system-sleep/91-facetimehd`) that unloads the camera before sleep. Unlike the audio driver, the camera driver is safe to load and unload while running.

Install with `./macbook-setup.sh camera`, then check:

```
v4l2-ctl --list-devices        # should list the FaceTime HD camera, e.g. /dev/video0
sudo dmesg | grep -i facetimehd
```

Test with `guvcview` (Cinnamon) or Snapshot (GNOME). The sensor's native size on this model is 848×588. If an app shows no camera, `sudo modprobe -r facetimehd && sudo modprobe facetimehd` usually wakes it; Cheese is known to work poorly with this driver.

### Wi-Fi and display

Wi-Fi connects on 5 GHz with the stock driver. If firmware is missing after a fresh Debian install, enable the `non-free-firmware` component and install `firmware-brcm80211` (the setup script does this). Display: fractional scaling in the desktop's display settings.

## Utilities

### Trackpad curve

The trackpad gets a Mac-like acceleration curve: precise for slow movements, more cursor travel for fast swipes. It aims for the balance of precision and reach that macOS has; it does not copy Apple's exact algorithm. The curve comes from the repository's Trackpad Curve app and has three handles: slow movements (finger up to about 10 mm/s, careful aiming), medium (about 100 mm/s, everyday movement) and fast (400 mm/s and faster, swipes across the screen).

**Starting values:** slow 0.5, medium 1.25, fast 1.92, the values the repository's author tuned for this Mac. Higher means more cursor travel at that speed. These are not Linux's defaults: with the curve off, the desktop uses libinput's standard "adaptive" acceleration and its own speed slider (Cinnamon set it to 0.235 here).

- **GNOME on Wayland (Debian):** the repository's Trackpad Curve app, which loads a small library into GNOME Shell (Wayland gives apps no other way to set a custom curve).
- **X11 (Cinnamon on LMDE):** the X11 input driver accepts custom curves directly, so the `macbook-trackpad` tool sets the same curve with `xinput`: libinput's custom profile, 64 points with a step of 0.95, plus the app's flat scroll gain. No library, no sign-out, and it takes effect at once.

`macbook-trackpad` keeps the curve applied: an autostart entry runs `macbook-trackpad watch` at every login, which checks every 5 seconds and reapplies the curve after sleep, when the trackpad reconnects, or when Cinnamon resets the profile. Cinnamon's own speed slider has no effect while the curve is on.

**Trackpad window** (app menu → *MacBook Trackpad*, or `macbook-trackpad gui`). *Pointer* has a switch for the curve, a drawing of it (dashed: the starting values) and three sliders, each with a mark at its starting value. Changes apply as soon as you let go of a slider, and the window shows which acceleration is active. *Starting values* puts all three back. *Scrolling and tapping* sets Cinnamon's own options: natural scrolling, tap to click, tap and drag, and ignoring the trackpad while typing.

**Cinnamon on Wayland (Mint 27):** the session accepts no custom curve, so *Pointer* shows Cinnamon's own speed slider instead. The `trackpad` step still installs everything; the curve starts by itself when you log in to the X11 session *Cinnamon*. The commands below, except `gui` and `status`, need X11.

| Command | Effect |
| --- | --- |
| `macbook-trackpad gui` | The window described above |
| `macbook-trackpad status` | Settings, and whether the curve is active |
| `macbook-trackpad apply 0.5 1.25 1.92` | Set slow, medium and fast (these are the starting values) and apply at once |
| `macbook-trackpad off` / `on` | Back to the desktop's default acceleration / the curve again |

Ranges: slow 0.3–0.9, medium 1.0–1.8, fast 1.0–4.0. Settings are stored in `~/.config/macbook-trackpad/curve.conf`.

### Keyboard light timeout

On a Mac the keyboard backlight turns itself off after a while without typing and comes back at the first keypress. Linux desktops don't do this: Cinnamon's Power Management only dims the screen when inactive (checked 25 Nov 2026), and GNOME and KDE only touch the keyboard light together with the screen.

The `macbook-keylight` tool does it, as a small system service (`macbook-keylight.service`; reading the keyboard needs root):

- It watches the built-in keyboard and trackpad ("Apple SPI Keyboard" and "Apple SPI Touchpad").
- After the timeout without input (default 30 seconds) it fades the light out, and at the first keypress or touch it fades it back in to the level set before with F5/F6.
- If the light was switched off by hand, it stays off.
- It works the same on Cinnamon and GNOME, needs no extra packages, and sits idle between keypresses.

Change the timeout in the GUI (*Settings* page, 0–300 seconds, 0 = never turn off) or with `sudo macbook-keylight timeout 60`; the service picks it up within a second. The setting is in `/etc/macbook-keylight.conf`; `macbook-keylight status` shows it. To remove it: `sudo systemctl disable --now macbook-keylight.service`, then delete `/etc/systemd/system/macbook-keylight.service`, `/etc/macbook-keylight.conf` and `/usr/local/bin/macbook-keylight`.

### Boot menu theme and login window

On the 2304×1440 screen the plain GRUB boot menu has tiny text. Linux Mint's own boot menu theme comes in a large-text version for high-resolution screens, the package `grub2-theme-mint-2k` (it replaces the normal-size `grub2-theme-mint` if that is installed).

- **LMDE:** installed from Mint's repository.
- **Debian:** Mint's repository is not available, so the script downloads the same package file (`grub2-theme-mint-2k_1.2.3_all.deb`) from Mint's server and installs it.

The package normally points GRUB to its theme itself. If no `GRUB_THEME` setting exists afterwards, the script adds one in `/etc/default/grub.d/85-macbook-grub-theme.cfg`. Then it runs `update-grub`; the theme shows at the next start. To go back to the plain menu: `sudo apt remove grub2-theme-mint-2k`, delete that file if it exists, and run `sudo update-grub`.

**Login window (LMDE).** The login screen (slick-greeter) does not scale up by itself at 2304×1440, so its text is tiny; Cinnamon applies its own scaling only after login. The same step turns on the login window's HiDPI support, as *Login Window* → Settings → HiDPI support does: `enable-hidpi=on` under `[Greeter]` in `/etc/lightdm/slick-greeter.conf` (the old file is backed up next to it). Tested 3 Dec 2026. To undo it, switch HiDPI support back to Auto in *Login Window*.

## Maintenance

All maintenance goes through the same script (`rebuild`, `status`).

| Event | What to do |
| --- | --- |
| Kernel update | Boot the new kernel, run `./macbook-setup.sh rebuild`, then shut down fully and power on. Until then, speakers and Bluetooth use the stock drivers. The battery and camera modules rebuild themselves through DKMS. |
| SMC reset (Shift + Ctrl + Option + power) | The charge limit returns to 100%: `./macbook-setup.sh battery 80` |
| NVRAM reset | Harmless for Linux as long as `EFI/BOOT/BOOTX64.EFI` exists; set Linux as default again (Option, Ctrl + Enter) if needed. |
| New kernel series (not 6.12) | The guide scripts refuse it; keep using the 6.12 kernel until the project supports the new one. |
| Speaker or Bluetooth problem | Roll back from `/usr/local/src/macbook/macbook12-linux`: `sudo ./scripts/audio-rollback.sh --update-initramfs` (or `bluetooth-rollback.sh`), then a full shutdown. |
| Camera problem | `sudo dmesg \| grep -i facetimehd`; remove with `sudo dkms remove facetimehd/0.7.2-git4159eef --all` and delete `/etc/modules-load.d/facetimehd.conf`. |
| Suspend problem | `sudo journalctl -b -1 -k` after the forced restart; check `cat /sys/power/mem_sleep` (`[deep]` on LMDE, `[s2idle]` on Debian 13) and `sudo journalctl -b -k | grep 'PM: suspend'` (entry and exit times show how long it really slept) and the boot parameters with `./macbook-setup.sh status`. |

## Setup script and GUI

One script, `macbook-setup.sh`, repeats every step in this guide on a fresh install. It detects whether it runs on Linux Mint 27, LMDE 7 or Debian 13 and adapts; each step is skipped when already done, so it is safe to re-run. Run it as the normal user (it asks for the sudo password). It is meant for a clean install: everything it downloads or builds goes to `/usr/local/src/macbook` on that system, and nothing is shared between installs. It stops with a clear error on any other model, on any other system, or on a kernel other than Ubuntu's 7.0 (Mint 27) or Debian's 6.12 (LMDE, Debian).

Five files belong together in one folder: `macbook-setup.sh`, `macbook-setup-gui`, `macbook-kernel-mint.py` (builds the drivers on Mint 27), and the two tools it installs to `/usr/local/bin`: `macbook-trackpad` (trackpad step) and `macbook-keylight` (keyidle step).

```
bash ./macbook-setup.sh              # everything: drivers & hardware + utilities
bash ./macbook-setup.sh audio camera # one or more single steps or groups
bash ./macbook-setup.sh help         # list of steps
```

| Group | Command | What it does |
| --- | --- | --- |
| Drivers & hardware | `hardware` | All steps of this group |
| | `suspend` | Deep sleep, lid close, SSD udev rule, boot parameters, Wi-Fi sleep fix |
| | `keylight` | Keyboard backlight off during sleep; F5/F6 keys at every login |
| | `battery 80` | applesmc-next via DKMS, then sets the charge limit |
| | `audio` | Patches the guide scripts, builds and installs the speaker driver (volume muted at 5% first) |
| | `bluetooth` | Same for the Bluetooth driver |
| | `camera` | Camera firmware and calibration, facetimehd via DKMS, sleep hook, loads the driver |
| Utilities | `utils` | All steps of this group |
| | `trackpad` | Trackpad window and Mac-like curve (`macbook-trackpad` on Cinnamon; curve on X11 only; the Trackpad Curve app on GNOME/Wayland) |
| | `keyidle` | Keyboard light fades out after inactivity, back at the first key |
| | `grubtheme` | Linux Mint boot menu theme, large text; HiDPI login window on LMDE |
| Maintenance | `rebuild` | After a kernel update: speakers and Bluetooth for the new kernel |
| | `status` | Model, kernel, sleep mode, boot parameters, drivers, camera, charge limit, Wi-Fi, keyboard light and its timeout, trackpad, boot theme, programs blocking sleep |
| | `check-update` | Compares the script's version with the one on GitHub; changes nothing |

**GUI.** `macbook-setup-gui` is one window around the script (Python, GTK 3). Start it once from a terminal (`bash macbook-setup-gui` in the script's folder); it then adds itself to the app menu as **MacBook Setup**. If GTK 3 for Python is missing: `sudo apt install python3-gi gir1.2-gtk-3.0`.

| Page | What it does |
| --- | --- |
| Overview | The state of each part, and a *Rebuild drivers* button when a kernel update stopped the speakers or Bluetooth. Also shows the version, and checks GitHub for a newer one when the window opens |
| Setup steps | Tick steps, or *Select what's missing*; they run in a terminal inside the window, so password prompts, progress and warnings stay visible. Without `gir1.2-vte-2.91` a separate terminal opens |
| Settings | Battery charge limit from 50 to 100% (80% is the default), keyboard light timeout from 0 to 300 seconds (0 = never off; asks for your password), and the trackpad window |
| Details | The `status` report |

**Publishing a new version.** Raise `VERSION` near the top of `macbook-setup.sh` (the release date, for example `2026.12.30`; a second release that day is `2026.12.30.1`), then push to `main`. Copies with a lower number then report the update.

## Known issues

| Issue | Cause | Workaround |
| --- | --- | --- |
| Closing the lid does not sleep | The Claude desktop app holds a session inhibitor ("Electron"), even with its prevent-sleep option off; Cinnamon and GNOME respect it | Run `systemctl suspend -i` (ignores the app), or put it on a keyboard shortcut |
| No sound after muting the startup chime | The firmware seems to set up the speakers while playing the chime | Keep the chime on: no `StartupMute` NVRAM variable |
| GRUB settings ignored | A line appended to `/etc/default/grub` without a trailing newline merged two settings | Put local settings in `/etc/default/grub.d/90-local.cfg` |
| Keys and trackpad do not wake the Mac | In deep sleep (S3, LMDE) the SPI keyboard and trackpad are powered off | Open the lid or press the power button |
| Sleep started with the lid open (power-button menu or `systemctl suspend -i`) wakes up again after about 3 seconds (Mint 27, 30 Dec 2026; the power-button menu also on LMDE, deep sleep, 25 Nov 2026) | On Mint 27: the lid sensor (`LID0`) wakes the Mac. With only its wake-up switched off, the Mac slept 71 seconds until the power button was pressed; switching off only the keyboard and trackpad did not help. On LMDE (30 Dec 2026, kernel 6.12.122): not solved. With the lid sensor's wake-up switched off by hand in `/proc/acpi/wakeup`, the Mac slept 25 and 31 seconds, but with Mint's sleep hook it still woke after 4 seconds, for a reason not found | On Mint 27 the setup script installs a sleep hook, `/usr/lib/systemd/system-sleep/93-lid-wake`, that switches the lid sensor's wake-up off only when the lid is open at that moment, and back on after waking. Wake the Mac with the power button in that case; opening the lid does not wake it, even if you closed it in the meantime. On LMDE the script does not install this hook: close the lid, or pick Suspend with the keyboard |
| Sleep with the camera in use | The sleep hook cannot unload a camera that an app still holds | Close video calls and camera apps before closing the lid |

## Sources

- [fanks/macbook12-linux](https://github.com/fanks/macbook12-linux): Debian 13 guides for audio, Bluetooth and suspend on MacBook10,1
- [c---/applesmc-next](https://github.com/c---/applesmc-next): battery charge thresholds for Intel Macs
- [patjak/facetimehd](https://github.com/patjak/facetimehd): FaceTime HD camera driver
- [patjak/facetimehd-firmware](https://github.com/patjak/facetimehd-firmware): camera firmware and calibration file extraction
- [Linux Mint GRUB theme](https://packages.linuxmint.com/pool/main/g/grub2-theme-mint/): `grub2-theme-mint-2k` package
- [leifliddy/macbook12-audio-driver](https://github.com/leifliddy/macbook12-audio-driver): original Cirrus speaker driver, and the version used on Mint 27
