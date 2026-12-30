# macbook12-mint

Linux Mint on the 12-inch MacBook (2017).

A setup script, a small GUI and two helper tools that make **Linux Mint 27**, **LMDE 7** (Linux Mint Debian Edition) or **Debian 13** run well on the **2017 12-inch MacBook (`MacBook10,1`)**. That covers speakers, Bluetooth, the FaceTime HD camera, deep sleep, a battery charge limit, a Mac-like trackpad and a keyboard light that turns itself off.

The 2017 12-inch MacBook can't run current macOS, and its last supported release, Ventura, no longer gets updates. With Linux it gets a supported system with security updates, and on this machine Linux feels much faster than macOS did.

> Developed and used daily on LMDE 7 with Cinnamon (X11). Linux Mint 27 support is new: sound, Bluetooth, the camera, sleep, the charge limit and the trackpad curve (X11) were tested on one Mac on 30 Dec 2026. Other Ubuntu-based Mint versions are not supported. Debian 13 with GNOME (Wayland) is supported too, with the differences listed below. Only `MacBook10,1` is supported. The script stops on any other model.

## What works

| Feature | Status | How |
| --- | --- | --- |
| Keyboard, trackpad, Wi-Fi (5 GHz), display scaling | Works | Stock kernel drivers |
| Speakers and headphone jack | Works | Patched Cirrus CS4208 driver, from [fanks/macbook12-linux](https://github.com/fanks/macbook12-linux); on Mint 27 from [leifliddy/macbook12-audio-driver](https://github.com/leifliddy/macbook12-audio-driver) |
| Built-in microphone | Works | Cirrus CS4208 codec, tested with the patched driver installed |
| Bluetooth | Works | Patched `hci_uart` driver, from [fanks/macbook12-linux](https://github.com/fanks/macbook12-linux) |
| FaceTime HD camera | Works | [facetimehd](https://github.com/patjak/facetimehd) driver (DKMS) plus Apple's camera firmware 5.60.0 |
| Sleep and lid close | Works | Deep sleep (S3) on Mint 27 and LMDE, s2idle on Debian 13, using an SSD udev rule, boot parameters (module options on Mint 27) and a Wi-Fi sleep hook |
| Battery charge limit | Works | [applesmc-next](https://github.com/c---/applesmc-next) (DKMS), set to 80% by default |
| Keyboard backlight (F5/F6, off during sleep) | Works | Sleep hook, plus a udev rule that restarts UPower |
| Mac-like trackpad curve | Works | `macbook-trackpad` on X11 (Cinnamon), Trackpad Curve app on GNOME/Wayland. In Cinnamon's Wayland session the curve is not available; there the window sets Cinnamon's own pointer speed |
| Keyboard light timeout | Works | `macbook-keylight` service fades the light out when idle and back in at the first key |
| Large-text boot menu and login window | Works | Linux Mint's `grub2-theme-mint-2k` theme; HiDPI login window on Mint 27 and LMDE |

Deep sleep drains about **2.5% of the battery per hour** (≈40 h on a full charge), compared with about 4.9% per hour in s2idle. On this Mac the chip never reaches its low-power idle state in s2idle.

## Requirements

- 2017 12-inch MacBook (`MacBook10,1`)
- Linux Mint 27 "Adrien", LMDE 7 "Gigi" or Debian 13 "Trixie", amd64
- The system's own kernel series: Ubuntu's **7.0** (`7.0.0-x-generic`) on Mint 27, Debian's **6.12** (`6.12.x-amd64`) on LMDE and Debian. The audio and Bluetooth builds are tied to it.
- An internet connection. The script downloads the driver sources, the kernel source package and the camera firmware.

## Quick start

1. **Install Linux** on the whole disk. Hold Option at power-on and pick the USB stick's *EFI Boot*. If you're replacing macOS, read [Removing macOS completely](GUIDE.md#removing-macos-completely) first: it covers the fallback boot file, the NVRAM reset and setting Linux as the default.
2. **Update and reboot** into the current kernel:

   ```sh
   sudo apt update && sudo apt full-upgrade
   sudo apt install git
   ```

   Then restart, so the new kernel is running before the drivers are built.

3. **Get this repository and run the script** as your normal user, not with sudo. The script asks for your password when it needs it.

   ```sh
   git clone https://github.com/tittoproject/macbook12-mint.git
   cd macbook12-mint
   bash ./macbook-setup.sh          # everything
   ```

4. **Shut down fully** (not restart), then power on. The new audio and Bluetooth drivers become active only after a cold boot.
5. **Check:** `./macbook-setup.sh status`

The first time, test the speakers at low volume as described in the [audio guide](https://github.com/fanks/macbook12-linux/blob/main/docs/audio.md). The script mutes the output and sets it to 5% before installing the audio driver.

## Steps

The script detects Mint 27, LMDE or Debian and adapts. It checks the model, the system and the kernel before changing anything. Each step is skipped when it's already done, so you can safely run it again. You can run one or more steps by name:

```sh
bash ./macbook-setup.sh audio camera   # single steps
bash ./macbook-setup.sh help           # list all steps
```

| Group | Command | What it does |
| --- | --- | --- |
| Drivers & hardware | `hardware` | All steps in this group |
| | `suspend` | Sleep mode, lid close, SSD udev rule, boot parameters, Wi-Fi sleep fix |
| | `keylight` | Keyboard backlight off during sleep; F5/F6 work at every login |
| | `battery [N]` | applesmc-next via DKMS, then sets the charge limit (default 80) |
| | `audio` | Builds and installs the speaker driver |
| | `bluetooth` | Builds and installs the Bluetooth driver |
| | `camera` | Camera firmware and calibration, facetimehd via DKMS, sleep hook |
| Utilities | `utils` | All steps in this group |
| | `trackpad` | Trackpad window (speed, scrolling, tapping) and Mac-like curve |
| | `keyidle` | Keyboard light timeout service |
| | `grubtheme` | Linux Mint boot menu theme, large text; HiDPI login window on Mint 27 and LMDE |
| Maintenance | `rebuild` | After a kernel update: rebuilds the speaker and Bluetooth drivers |
| | `status` | Model, kernel, sleep mode, drivers, camera, charge limit, Wi-Fi, keyboard light, trackpad, boot theme, and programs blocking sleep |
| | `check-update` | Checks whether GitHub has a newer version; changes nothing |

Everything the script downloads or builds goes to `/usr/local/src/macbook`, owned by your user (the driver builds refuse to run as root). Keep that folder, because `rebuild` and the rollback scripts need it.

To use s2idle instead of deep sleep on Mint 27 or LMDE, run `SLEEP_MODE=s2idle ./macbook-setup.sh suspend`.

## GUI

```sh
bash ./macbook-setup-gui
```

The first time you run it, it adds itself to the app menu as **MacBook Setup**. If you move the folder, run it once from there to update that entry. It needs GTK 3 for Python (`python3-gi gir1.2-gtk-3.0`), which Mint includes. The window has four pages:

- **Overview**: what works, what is missing, a warning when a kernel update means the drivers must be rebuilt, and a notice when GitHub has a newer version
- **Setup steps**: tick steps, or let it select what's missing. They run in a terminal inside the window, or in a separate one if `gir1.2-vte-2.91` is not installed
- **Settings**: battery charge limit (50–100%), keyboard light timeout (0–300 s, 0 = never off) and the trackpad window
- **Details**: the full status report

<img src="docs/images/setup-gui.png" alt="MacBook Setup overview page listing the state of each part" width="560">

<img src="docs/images/setup-steps.png" alt="Setup steps window with a checkbox for each step" width="560">

## Helper tools

Both tools are installed to `/usr/local/bin` by their setup steps.

**`macbook-trackpad`** opens as **MacBook Trackpad** in the app menu. On X11 (Cinnamon) it applies a custom libinput acceleration curve through `xinput`: precise for slow movements, more travel for fast swipes. The curve is reapplied automatically after login, sleep and trackpad reconnects. In Cinnamon's Wayland session, which accepts no custom curve, the window offers Cinnamon's pointer speed instead. Scrolling and tapping can be set in both.

<img src="docs/images/trackpad-curve.png" alt="Trackpad window on X11 with a drawing of the curve and sliders for slow, medium and fast movements" width="560">

<img src="docs/images/trackpad-wayland.png" alt="Trackpad window in Cinnamon's Wayland session with a pointer speed slider" width="560">

```sh
macbook-trackpad gui                    # the window (Wayland: only this one)
macbook-trackpad apply 0.5 1.25 1.92    # slow, medium, fast (starting values)
macbook-trackpad off | on | status
```

**`macbook-keylight`** is a small system service. After a period with no typing or trackpad use (30 s by default) it fades the keyboard light out, and it fades back in at the first key to the level you set with F5/F6. If you switched the light off yourself, it stays off.

```sh
sudo macbook-keylight timeout 60
macbook-keylight status
```

## Updating this script

```sh
bash ./macbook-setup.sh check-update   # is there a newer version on GitHub?
git pull                               # get it, if you used git clone
```

The check compares version numbers and changes nothing. MacBook Setup does the same check each time you open it, by reading one file from GitHub; the script itself only checks when you ask. After updating, run the steps you use again: whatever is already up to date is skipped.

## After a kernel update

Boot the new kernel, run `./macbook-setup.sh rebuild`, then shut down fully and power on. The battery and camera modules rebuild themselves through DKMS. Until you do, the stock drivers load: no speakers and no Bluetooth, but nothing breaks. The script refuses a kernel series other than 7.0 on Mint 27 and 6.12 on LMDE and Debian. Stay on that series; on Mint 27, don't install a newer HWE kernel yet.

Never unload or reload the audio driver while the system is running (`rmmod`, `modprobe -r`). It's known to crash the kernel.

## Known issues

| Issue | Workaround |
| --- | --- |
| Closing the lid doesn't suspend while some Electron apps are running (they hold a sleep inhibitor) | Use `systemctl suspend -i`, for example on a keyboard shortcut |
| Keys and trackpad don't wake the Mac from deep sleep (they're powered off) | Open the lid or press the power button |
| *Suspend* from the power menu, with the lid open, sometimes wakes up within seconds (LMDE) | Close the lid, pick Suspend with the keyboard, or use `systemctl suspend -i`. The fix the script installs on Mint 27 did not work on LMDE. On Mint 27, wake the Mac with the power button if it went to sleep with the lid open |
| No sound after muting the startup chime | Keep the chime on: don't set the `StartupMute` NVRAM variable |
| Deep sleep bounces back at once on Debian 13 + GNOME | The script uses s2idle on Debian |
| Sleep fails while an app is using the camera | Close camera apps before closing the lid |

## Linux Mint 27 next to another Linux

If another Linux on the same Mac provides the boot menu (for example LMDE), Mint 27's own GRUB settings are never read. The `suspend` step therefore uses module options and a systemd setting on Mint 27 instead of boot parameters, and `grubtheme` leaves the boot menu alone and only scales the login window. Run `grubtheme` on the system that owns the menu.

## More detail

[GUIDE.md](GUIDE.md) is the full write-up. It covers hardware details, removing macOS, what each fix changes and why, the sleep power measurements, the camera firmware, and troubleshooting.

## Credits

This project builds on others' work:

- [fanks/macbook12-linux](https://github.com/fanks/macbook12-linux): Debian 13 audio, Bluetooth and suspend fixes, and the Trackpad Curve app. `macbook-trackpad` ports its curve math (MIT). The setup script clones the repository and applies two small local patches so it runs on LMDE and on Macs without Secure Boot. On Mint 27, `macbook-kernel-mint.py` reuses its install and rollback code.
- [leifliddy/macbook12-audio-driver](https://github.com/leifliddy/macbook12-audio-driver) and [leifliddy/macbook12-bluetooth-driver](https://github.com/leifliddy/macbook12-bluetooth-driver): the original driver work, and the speaker driver used on Mint 27
- [patjak/facetimehd](https://github.com/patjak/facetimehd) and [patjak/facetimehd-firmware](https://github.com/patjak/facetimehd-firmware): camera driver and firmware extraction
- [c---/applesmc-next](https://github.com/c---/applesmc-next): battery charge thresholds
- [Linux Mint](https://linuxmint.com/): the `grub2-theme-mint-2k` boot theme

## License

The scripts and tools in this repository are released under the [MIT License](LICENSE). Drivers, firmware and other software that the script downloads keep their own licenses and aren't included here.

This project comes with no warranty. It changes boot settings, installs kernel modules and writes to the Mac's SMC. Read the [guide](GUIDE.md) before running it, and use it at your own risk.
