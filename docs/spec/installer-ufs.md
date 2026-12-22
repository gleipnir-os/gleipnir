# GleipnirOS internal-storage installer (Odin 3 Portal)

Status: implemented in 1.4.5 (tested on a factory Odin 3 Portal: card, UFS and Android all boot). Target: a factory Odin 3 Portal (Android on the whole UFS, vendor UEFI ABL with SMBIOS).

## Goal

Install GleipnirOS on the internal storage (UFS) next to Android, from GleipnirOS running on a microSD card, and
undo it ("Restore Android"). Nothing in this flow writes the bootloader (ABL/XBL), any other UFS LUN, or the
Android system partitions.

## How the pieces fit (proposed product flow)

| Step | Who | Where |
|---|---|---|
| Write a GleipnirOS image to the microSD | "Another OS" app (device maker, Android) or balenaEtcher on a computer | Android / PC |
| Boot from the card | Vendor ABL boot menu (BOOT MODE = UEFI, UEFI SOURCE = SD) | ABL |
| Move GleipnirOS to the UFS (this spec) | `gleipnir-install` on the card | GleipnirOS |
| Choose Android / UFS / SD at boot | Vendor ABL boot menu; later the "Another OS" app and a GleipnirOS "Reboot to Android" action, if the ABL exposes its boot setting to the OS (open question 1) | ABL / Android / GleipnirOS |

## Disk layout (UFS LUN 0, `/dev/sda`, 4096-byte sectors)

Factory: partitions 1–16 (Android system, untouched), 17 `userdata` to the end of the disk.

After install:

| # | Name | Type | Size | Content |
|---|---|---|---|---|
| 1–16 | (factory) | (factory) | (factory) | untouched |
| 17 | `userdata` | factory type `1b81e7e6-…` | up to the Android total the user picks | Android data (erased; Android formats it on first boot) |
| 18 | `gleipnir_esp` | EFI System | 512 MiB | FAT32, label `ARMADA`: bridge, device trees, BLS entries |
| 19 | `gleipnir_boot` | Linux | 1 GiB | ext4, label `boot` |
| 20 | `gleipnir_root` | Linux root (arm64) | rest of the disk | btrfs, label `root`, subvolume `root` |

The user picks Android's total share of the disk, system partitions included: 32, 64 or 128 GiB, or any whole number
from 32. Partition 17 ends exactly there, so GleipnirOS starts on a round boundary (for example at 64 GiB), with at
least 16 GiB of `userdata` and 24 GiB for GleipnirOS.

Shrinking `userdata` erases Android's data: f2fs cannot shrink and Android encrypts it. Resizing #17 without clearing
it leaves Android in a boot loop (seen in testing), so the installer zeroes the first 16 MiB of the new #17. Android
then formats its data on the next start, or opens recovery, where "Wipe data/factory reset" formats `/data` and
`/metadata` (seen in testing). The installer never writes #1–#16, `/metadata` included.

## Installer (`gleipnir-install`, runs as root on the card system)

1. **Checks (any failure stops before writing):**
   - running from `/dev/mmcblk*`;
   - nothing on `/dev/sd*` mounted;
   - model `Odin 3 Portal` (SMBIOS);
   - `/dev/sda` sector size 4096;
   - GPT entries 1–16 exist (their names and types are not checked, so a vendor update that renames one does not block the installer; they are never written), and #17 is `userdata` with the Android data type, up to the last usable LBA, with no #18 (factory state); `format`/`deploy`/`finalize`/`verify` accept an existing GleipnirOS install (#18–#20 with our names);
   - the image `ghcr.io/gleipnir-os/gleipnir-os:stable` resolvable (or `--offline`);
   - bootloader digests recorded (checked again at the end).
2. **Plan shown to the user:** a dry run (`sgdisk -P`) of the new table. Then two warnings with a 10-second pause each and two typed confirmations on the terminal: "everything in Android will be erased" → `INSTALL`; a summary (Android total, GleipnirOS size, Android data ERASED) → `ERASE ANDROID DATA`.
3. **Backup:** this device's own GPT (`sgdisk -b`), on the card and inside the new ESP afterwards, with sha256. "Restore Android" uses it.
4. **Partition:** delete #17, recreate it (same name and type, new size), create #18–#20; `sgdisk -v`, `partprobe`; zero the first 16 MiB of #17.
5. **Format:** `mkfs.vfat -F32 -n ARMADA`, `mkfs.ext4 -L boot`, `mkfs.btrfs -L root` plus subvolume `root`. Fresh UUIDs, so they never clash with the card.
6. **Install:** `bootc install to-filesystem` of `ghcr.io/gleipnir-os/gleipnir-os:stable` (pulled to the card's container storage) into the mounted target (root, `/boot`, `/boot/efi`). With `--offline`, `bootc image copy-to-storage` exports the system running on the card instead (no network). Tested: offline downloads 0 GB but takes about three times as long (the export is uncompressed, 14.9 GB) and gets a new manifest digest, so the first update offers the same version again; that is why the network install is the default. The temporary image is removed afterwards. Kernel arguments as the card image, `rootflags=subvol=/root` included (btrfs's default subvolume is the top level, ID 5, on both). The origin is `:stable`, so the UFS install updates through Steam like the card. One progress line: GB written, GB downloaded (0 when offline works), elapsed time.
7. **Finalize:** the same steps as `tools/build-disk.sh` (to be shared in one script later):
   - drop the installer's EFI files;
   - run the image's `armada-efi-update`;
   - add the bridge (sha256 = `bridge.lock`) and the device trees;
   - add the mount units for `/`, `/boot`, `/boot/efi` by UUID.
8. **Checks after (`verify`):** the same gates as `build-disk.sh` (BLS entry with `rootflags=subvol=/root`, one deployment, origin `:stable`, DTB, no flashing material on the ESP, `boot-efi.mount`), bootloader digests unchanged, then `INSTALL-OK`. Runs from the card, or read-only from the UFS install itself.
9. **Tell the user:**
   - to boot GleipnirOS from the UFS: ABL menu, UEFI SOURCE = UFS (or remove the card);
   - Android's next start formats its data, or opens recovery: "Wipe data/factory reset".

## Restore Android (`gleipnir-install restore-android`)

Runs from the card. Deletes #18–#20, grows #17 back to the last usable LBA and zeroes its first 16 MiB. This erases
GleipnirOS on the internal storage **and Android's data**; both warnings say so, with the same two typed
confirmations (`RESTORE`, then `ERASE ANDROID DATA`) and the same digest checks as the install.

## Bridge change needed (v6)

Today the bridge finds its files with `search --label ARMADA`. With GleipnirOS on both the card and the UFS, that
label exists twice. v6 takes the device the bridge was loaded from (`$cmdpath`) first, and falls back to the label.
The card bridge then always boots the card, and the UFS bridge always boots the UFS. The kernel's `root=UUID=` is
already unique per install. A bridge bump goes through `GLEIPNIR_BRIDGE_BUMP=1` and review, as usual.

## First run

Step by step over SSH, one phase at a time (checks → dry run → partition → format → install → finalize → checks),
each phase a separate command with its log, on the factory-reset Odin 3 Portal.

## Next version (agreed)

- 1.4.6: graphical front-end on top of the same phases: Android size picker (32/64/128/custom) with a drawing of the disk, the same two warnings and confirmations, live counters that visibly grow (MB written, MB downloaded, elapsed time; no percentage, since the final size is not known in advance), one progress bar per phase, a summary with the bootloader digests, and "Restore Android".

## Out of scope for now

- Odin 3 support.

## Open questions

1. **Boot selection from the OS.** Does the vendor ABL keep BOOT MODE and UEFI SOURCE in a UEFI variable (or another store) that Android and Linux can set, ideally as a one-shot "next boot"? If yes, GleipnirOS can offer "Reboot to Android", and the "Another OS" app can set UEFI/SD/UFS, with no bootloader writes. To ask the ABL author; we can read the existing variables now.
2. What does the ABL do in UEFI mode when no ESP is found, or when the EFI application exits? (Fallback to Android would give a no-write "Android" entry in the bridge menu.)
3. Android total: 32, 64 or 128 GiB suggested, any whole number from 32 accepted.
4. Where the ABL keeps the SD/UFS choice: not `devinfo` (unchanged) and not provable from `uefivarstore`, which changes on every boot (as does `logfs`).
