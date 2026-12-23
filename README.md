# Gleipnir

> **Status: proof of concept.** Test image for the AYN Odin 3 Portal (Odin 3 support in progress). Use at your own risk; nothing here writes the device's bootloader.

Gleipnir brings **GleipnirOS**, a gaming-handheld Linux OS, to AYN handhelds based on the Qualcomm SM8750 platform
(Odin 3 and Odin 3 Portal), booting through the vendor's UEFI bootloader, without ever writing it.

GleipnirOS is a derived [bootc](https://bootc-dev.github.io/) image of [Armada OS](https://github.com/armada-os/armada):
the Armada image (pinned by digest) plus a small Gleipnir layer. Updates are atomic and incremental, with rollback.

## What the Gleipnir layer does
- **No bootloader writes, ever.** The bootloader updater and its images are removed from the image; anything able to
  write firmware, partitions or the ESP is removed or replaced by a dummy, and the build fails if it comes back.
- **UEFI bridge**: a standalone GRUB on the ESP that picks the device tree by SMBIOS model and boots the OS.
- **Device fixes**: audio profile, 3.5 mm jack (device tree), trigger calibration.
- **Curated updates**: a new Armada release reaches devices only after we build and test it.

## Install
- **microSD**: flash the image, insert, and boot with the boot menu set to BOOT MODE = UEFI, UEFI SOURCE = SD. Internal storage is not touched.
  If Android ever offers to "format" or "set up" the card, **say no**: that erases GleipnirOS.
- **Internal storage, dual boot with Android**: from GleipnirOS running on the card, the GleipnirOS Installer (offered
  at first boot in Game Mode, and on the Desktop) or `sudo gleipnir-install` (phases `plan` → `partition` → `format` →
  `deploy` → `finalize` → `verify`; see `docs/spec/installer-ufs.md`). You choose Android's total size (32, 64 or
  128 GiB, or more). The internal storage gets a copy of the card, with your settings, Wi-Fi and Steam, in about
  5 minutes and with no download. Then boot with UEFI SOURCE = UFS.
  **This erases everything in Android** (apps, games, saves, photos). On its next start Android formats its data, or opens
  recovery: choose "Wipe data/factory reset". The installer asks twice before writing anything.
- **Restore Android** (`gleipnir-install restore-android`) removes GleipnirOS from the internal storage and gives the whole
  disk back to Android. **It erases Android's data too**, and asks twice as well.
- The bootloader is never written by any of these steps.

## Repository layout

| Path | Contents |
|---|---|
| `os/` | GleipnirOS image: `Containerfile`, `rootfs/` (our layer), `bridge/` (GRUB config), `dtb/` (device-tree fixes) |
| `tools/` | Local build scripts (Lima VM) and the build VM definition |
| `firmware/` | Local firmware extraction from the device's Android partitions (fallback for a public release) |
| `devices/` | Per-device data |
| `docs/` | Decisions and specifications |

## Requirements
- AYN Odin 3 or Odin 3 Portal with AYN firmware that has UEFI boot support (delivered by AYN).

## License
GPL-2.0-or-later (see `LICENSE`), like Armada OS, on which GleipnirOS is based. Device tree changes are GPL-2.0-only,
as the kernel requires. The image redistributes Armada and the firmware Armada ships (see `docs/decisions.md`).
The Odin logo used on test devices is the device maker's art and is not part of this repository.

Copyright © The Gleipnir Authors.
