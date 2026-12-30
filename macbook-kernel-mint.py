#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Speaker and Bluetooth drivers for Linux Mint 27 (Ubuntu 7.0 kernel).

fanks/macbook12-linux only supports Debian's 6.12 kernel. This wrapper keeps its
checked install and rollback code (scripts/lib/kernel.py, pinned by checksum) and
replaces what differs on Mint 27: the system check, the kernel source package,
the compiler, and the audio driver, which moved to snd_hda_codec_cs420x in 6.17.

The drivers are built from the exact source of the installed kernel. A nearly
matching source can build and load, then crash the kernel, because Ubuntu changes
private audio structures. Without an exact match the build stops.

Usage (normally through macbook-setup.sh):
  macbook-kernel-mint.py KERNEL_PY audio|bluetooth build DIR [--source-deb DEB]
  sudo macbook-kernel-mint.py KERNEL_PY audio|bluetooth install [--dry-run] [--update-initramfs] DIR
  sudo macbook-kernel-mint.py KERNEL_PY audio|bluetooth rollback [--dry-run] [--update-initramfs]
"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import types
from pathlib import Path

# fanks/macbook12-linux 461270478f8db22e2561c54376820a44558e8cff
KERNEL_PY_SHA256 = "57013e0b74a2aaffcd3d409dd20b9f252b455f04f664a79657d8969f504631f6"

# leifliddy/macbook12-audio-driver, 28 Dec 2026 (speakers locked to 44.1 kHz again)
AUDIO_COMMIT = "07c58ede79df266c60e9f7705d7a8cee6640ab28"
AUDIO_FILES = {
    "patch_cirrus/cs420x.c": "3a84e8399367409298ece9992d2e61056cd672207c3f89e4cd2372cc3ae1620c",
    "patch_cirrus/Makefile_cs420x": "fc95605414785d92be55adc7e2b3ce8da20caaf71df78c0aeab675ad400a4c0f",
    "patch_cirrus/patch_cirrus_a1534_headset.h": "e5a44712e15697239bd09219b41b46fc67a8f5bc76dc3f83def6b4bf4c220a5e",
    "patch_cirrus/patch_cirrus_a1534_pcm.h": "2c384e99cf71b42eab5599e0a000274c2799e62885cc3980794bc1b907697087",
    "patch_cirrus/patch_cirrus_a1534_setup.h": "06fe874e12fc6c77e6e8f6203369d3f8f86625a241bee283e603945c80bd2073",
}
SOFTVOL_NAME = "51-macbook-cs4208-softvol.conf"
SOFTVOL_SOURCE = "contrib/wireplumber/wireplumber.conf.d/" + SOFTVOL_NAME
SOFTVOL_SHA256 = "17b160949ecd97e7a90e12af8cb56678e0b1fcd89834ce6e735a8cc524ff52b4"

KERNEL_RE = r"7\.0\.0-[0-9]+-generic"
GCC = "gcc-15"
# Kernel subtree to unpack for each driver, and the folder inside it to build
SUBTREES = {"audio": ("sound/hda", "codecs/cirrus"), "bluetooth": ("drivers/bluetooth", ".")}


def load(path):
    """Import exactly the reviewed kernel.py: it runs as root during install."""
    data = Path(path).read_bytes()
    if hashlib.sha256(data).hexdigest() != KERNEL_PY_SHA256:
        sys.exit(f"ERROR: {path} is not the reviewed version; not running it.")
    module = types.ModuleType("macbook12_kernel")
    module.__file__ = str(path)
    exec(compile(data, str(path), "exec"), module.__dict__)
    return module


def platform(kernel):
    if Path("/sys/class/dmi/id/product_name").read_text().strip() != "MacBook10,1":
        km.fail("Only the tested 2017 MacBook10,1 is supported.")
    release = dict(line.split("=", 1) for line in Path("/etc/os-release").read_text().splitlines() if "=" in line)
    if release.get("ID", "").strip('"') != "linuxmint" or release.get("VERSION_ID", "").strip('"') != "27":
        km.fail("This builder requires Linux Mint 27.")
    if not re.fullmatch(KERNEL_RE, kernel):
        km.fail(f"Only Ubuntu's 7.0 generic kernel is supported; found {kernel}.")
    if km.run("dpkg", "--print-architecture") != "amd64":
        km.fail("Expected an amd64 system.")


def secure_boot():
    # The 2017 MacBook has no Secure Boot: mokutil then exits with an error
    result = subprocess.run(["mokutil", "--sb-state"], text=True, capture_output=True)
    if "SecureBoot enabled" in result.stdout:
        km.fail("Secure Boot is enabled; unsigned modules cannot be loaded.")
    lockdown = Path("/sys/kernel/security/lockdown")
    if lockdown.exists() and "[none]" not in lockdown.read_text():
        km.fail("Kernel lockdown is enabled; unsigned modules cannot be loaded.")
    enforce = Path("/sys/module/module/parameters/sig_enforce")
    if enforce.exists() and enforce.read_text().strip().lower() in ("y", "1"):
        km.fail("The kernel requires signed modules.")


def fetch_pinned(name, checksum, output):
    km.run("curl", "--fail", "--location", "--proto", "=https", "--tlsv1.2", "--silent", "--show-error", "--retry", "3",
           f"https://raw.githubusercontent.com/leifliddy/macbook12-audio-driver/{AUDIO_COMMIT}/{name}",
           "--output", output, capture=False)
    if km.digest(output) != checksum:
        km.fail("Pinned upstream file checksum mismatch: " + name)


def prepare_audio(source, destination):
    for name, checksum in AUDIO_FILES.items():
        target = "Makefile" if name.endswith("Makefile_cs420x") else Path(name).name
        fetch_pinned(name, checksum, source / target)
    # Same edit as upstream's prepare script: the callback was renamed in 6.17
    path = source / "patch_cirrus_a1534_pcm.h"
    path.write_text(path.read_text().replace(".free", ".remove"))
    fetch_pinned(SOFTVOL_SOURCE, SOFTVOL_SHA256, destination / SOFTVOL_NAME)


def prepare_bluetooth(source):
    path = source / "hci_bcm.c"
    text = path.read_text()
    # The same two blocks fanks and leifliddy remove; both must match exactly once
    for block in ("\terr = dev->set_device_wakeup(dev, powered);\n\tif (err)\n\t\tgoto err_revert_shutdown;\n\n",
                  "err_revert_shutdown:\n\tdev->set_shutdown(dev, !powered);\n"):
        if text.count(block) != 1:
            km.fail("Bluetooth source layout changed; refusing to guess a patch.")
        text = text.replace(block, "", 1)
    path.write_text(text)
    lines = [line for line in (source / "Makefile").read_text().splitlines() if line.startswith("hci_uart-")]
    if not any("hci_bcm.o" in line for line in lines) or any(line.endswith("\\") for line in lines):
        km.fail("Bluetooth Kbuild layout changed; review required.")
    (source / "Kbuild").write_text("obj-m := hci_uart.o\n" + "\n".join(lines) + "\n")


def build(args):
    if os.geteuid() == 0:
        km.fail("Build as your normal user, without sudo.")
    kernel = os.uname().release
    platform(kernel)
    for command in (GCC, "make", "curl", "apt-get", "dpkg-deb", "tar", "bzip2", "modinfo"):
        if not shutil.which(command):
            km.fail(f"Missing prerequisite: {command}")
    headers, image = "linux-headers-" + kernel, "linux-image-" + kernel
    if km.package(headers, "source:Package") != "linux":
        km.fail("Expected headers from Ubuntu's 'linux' source package.")
    version = km.package(headers, "source:Version")
    if km.package(headers, "Version") != km.package(image, "Version"):
        km.fail("Image and header package versions differ. Update, restart and try again.")
    if not re.search(r"^CONFIG_GCC_VERSION=15[0-9]{4}$", Path("/boot/config-" + kernel).read_text(), re.M):
        km.fail("Expected a kernel built with GCC 15; review compiler compatibility first.")

    base = "linux-source-" + kernel.split("-")[0]
    destination = args.directory.expanduser().absolute()
    destination.mkdir(mode=0o700)  # Deliberately refuses an existing folder.
    if args.source_deb:
        archive = args.source_deb.expanduser().resolve()
    else:
        try:
            km.run("apt-get", "download", f"{base}={version}", cwd=destination, capture=False)
        except subprocess.CalledProcessError:
            km.fail(f"{base} {version} is no longer offered. Install all updates, restart into the newest kernel and try again.")
        packages = list(destination.glob(base + "_*.deb"))
        if len(packages) != 1:
            km.fail("Expected one downloaded kernel source package.")
        archive = packages[0]
    km.regular(archive)
    if km.run("dpkg-deb", "-f", archive, "Package") != base or km.run("dpkg-deb", "-f", archive, "Version") != version:
        km.fail("The source package must match the installed headers exactly: " + version)

    subtree, folder = SUBTREES[args.component]
    unpacked = destination / "package"
    print("Unpacking the kernel source...", flush=True)
    km.run("dpkg-deb", "-x", archive, unpacked, capture=False)
    km.run("tar", "-xjf", unpacked / f"usr/src/{base}/{base}.tar.bz2", "-C", destination, f"{base}/{subtree}", capture=False)
    shutil.rmtree(unpacked)
    source = destination / base / subtree / folder
    if args.component == "audio":
        prepare_audio(source, destination)
    else:
        prepare_bluetooth(source)

    km.run("make", "-j2", "-C", f"/lib/modules/{kernel}/build", f"M={source.resolve()}", "CC=" + GCC, "modules", capture=False)
    filename = km.COMPONENTS[args.component][1]
    candidate = destination / filename
    shutil.copyfile(source / filename, candidate)
    original = km.stock_module(kernel, args.component)
    if km.module_info(candidate, "vermagic") != km.module_info(original, "vermagic"):
        km.fail("Built module vermagic does not match the original.")
    manifest = {"format": 1, "component": args.component, "kernel": kernel, "source_version": version,
                "candidate_sha256": km.digest(candidate), "stock_sha256": km.digest(original),
                "source_deb_sha256": km.digest(archive)}
    if args.component == "audio":
        manifest["audio_commit"] = AUDIO_COMMIT
    (destination / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"Built only; no driver was loaded or installed.\nBuild directory: {destination}")


def install(args):
    if args.component == "audio":
        conf = args.directory.expanduser().resolve() / SOFTVOL_NAME
        km.regular(conf)
        if km.digest(conf) != SOFTVOL_SHA256:
            km.fail("The WirePlumber configuration in the build folder was changed.")
        km.SOFTVOL_TEXT = conf.read_text()
    stock_install(args)


if len(sys.argv) < 2 or sys.argv[1] in ("-h", "--help"):
    print(__doc__.strip())
    sys.exit(0 if len(sys.argv) > 1 else 2)
km = load(sys.argv.pop(1))
stock_install = km.install
km.platform, km.secure_boot, km.build, km.install = platform, secure_boot, build, install
km.SOFTVOL = Path("/etc/wireplumber/wireplumber.conf.d") / SOFTVOL_NAME
km.COMPONENTS = {
    "audio": ("snd_hda_codec_cs420x", "snd-hda-codec-cs420x.ko", "sound/hda/codecs/cirrus"),
    "bluetooth": ("hci_uart", "hci_uart.ko", "drivers/bluetooth"),
}
try:
    km.main()
except (OSError, RuntimeError, subprocess.CalledProcessError, ValueError, KeyError) as error:
    print(f"ERROR: {error}", file=sys.stderr)
    sys.exit(1)
