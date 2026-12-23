#!/bin/bash
# Build the GleipnirOS container image locally (no push).
#   tools/build-os.sh <version>      e.g. tools/build-os.sh 1.2
#   GLEIPNIR_SPLASH=/path/art.png tools/build-os.sh <version>   (8-bit RGBA PNG; not committed)
#   GLEIPNIR_BRIDGE_BUMP=1 tools/build-os.sh <version>          (accept a bridge that differs from os/bridge/bridge.lock)
# Steps (inside the VM): build the UEFI bridge (Fedora 44 GRUB, standalone), build os/Containerfile
# (multi-stage: DTB patch, then the image), run the release gates. Result: localhost/gleipnir-os:<version>
set -euo pipefail
VERSION="${1:?usage: tools/build-os.sh <version>}"
source "$(dirname "$0")/lib.sh"
log_start
{
echo "== build-os $VERSION $(date)"
vm_up
limactl shell "$VM" -- bash -c "rm -rf $WORK && mkdir -p $WORK"
limactl copy -r "$REPO/os/." "$VM:$WORK/"
# Optional local splash art kept outside git (e.g. vendor branding not yet cleared for publication).
if [ -n "${GLEIPNIR_SPLASH:-}" ]; then
  test -f "$GLEIPNIR_SPLASH"
  limactl copy "$GLEIPNIR_SPLASH" "$VM:$WORK/splash/gleipnir-splash.png"
  echo "splash: local override $(shasum -a 256 "$GLEIPNIR_SPLASH" | cut -d' ' -f1) ($GLEIPNIR_SPLASH)"
else
  echo "splash: repository art"
fi
limactl shell "$VM" env VERSION="$VERSION" WORK="$WORK" BUMP="${GLEIPNIR_BRIDGE_BUMP:-0}" bash -s <<'VM'
set -euo pipefail
cd "$WORK"
echo "-- bridge"
sudo podman run --rm --arch arm64 -v "$WORK/bridge:/b:z" registry.fedoraproject.org/fedora:44 bash -c '
  set -e; dnf -q -y install grub2-efi-aa64-modules grub2-tools-extra >/dev/null 2>&1
  echo "bridge grub: $(rpm -q grub2-efi-aa64-modules)"
  grub2-mkstandalone -O arm64-efi -o /b/BOOTAA64.EFI \
    --modules="part_msdos part_gpt fat search search_label regexp blscfg fdt smbios normal configfile echo test halt reboot linux true gzio efi_gop all_video" \
    "boot/grub/grub.cfg=/b/grub.cfg"' </dev/null
BSHA=$(sha256sum bridge/BOOTAA64.EFI | cut -d' ' -f1); echo "bridge sha256: $BSHA"
# Every bridge we build is kept in a cache on the VM disk, by sha256, so the pinned one survives Fedora updates.
CACHE=/work/bridge-cache; sudo mkdir -p "$CACHE"; sudo cp -n bridge/BOOTAA64.EFI "$CACHE/$BSHA.efi"
LOCK=$(sed -n 's/^sha256=//p' bridge/bridge.lock)
if [ "$BSHA" != "$LOCK" ]; then
  if [ "$BUMP" = 1 ]; then echo "bridge: NEW (bump requested); after testing, set sha256=$BSHA in os/bridge/bridge.lock"
  elif [ -f "$CACHE/$LOCK.efi" ] && [ "$(sha256sum "$CACHE/$LOCK.efi" | cut -d' ' -f1)" = "$LOCK" ]; then
       sudo cp "$CACHE/$LOCK.efi" bridge/BOOTAA64.EFI; BSHA=$LOCK
       echo "bridge: fresh build differs (Fedora GRUB update?); using the pinned bridge from the cache: $LOCK"
  else echo "bridge: $BSHA differs from the pinned $LOCK and the pinned one is not in $CACHE."
       echo "Refusing to ship an unreviewed bootloader. Re-run with GLEIPNIR_BRIDGE_BUMP=1 to accept it on purpose."; exit 1; fi
fi
echo "-- image"
sudo podman build --arch arm64 --build-arg BRIDGE_SHA="$BSHA" --build-arg GLEIPNIR_VERSION="$VERSION" \
  -t "localhost/gleipnir-os:$VERSION" -f Containerfile . </dev/null
echo "-- release gates"
I="localhost/gleipnir-os:$VERSION"
r() { sudo podman run --rm "$I" "$@" </dev/null; }
r grep -qx "PRETTY_NAME=\"GleipnirOS (Armada 20261109) $VERSION\"" /usr/lib/os-release
r grep -qx "DEFAULT_HOSTNAME=gleipnir" /usr/lib/os-release
r grep -qx "SCREEN_WIDTH=1920" /usr/lib/environment.d/60-gleipnir-screen.conf
r grep -qx "SCREEN_HEIGHT=1080" /usr/lib/environment.d/60-gleipnir-screen.conf
r sha256sum /usr/lib/gleipnir/BOOTAA64.EFI | grep -q "^$BSHA "
r test -f /usr/lib/gleipnir/dtbs/cq8725s-ayn-odin3portal.dtb
r test -L /usr/share/alsa/ucm2/conf.d/sm8750/AYNTechnologiesCo.Ltd.-Odin3Portal.conf
r sh -c 'test "$(head -c 4 /usr/share/armada/splash/splash.asp)" = ASP1'
r sh -c 'lsinitrd -f usr/lib/systemd/system/armada-splash-initrd.service /usr/lib/modules/*/initramfs.img | grep -q "Starting GleipnirOS - based on Armada"'
r sh -c 'test -z "$(find / -xdev -iname "*abl*.elf" 2>/dev/null)"'
sudo podman images "localhost/gleipnir-os"
echo "GATES-OK"
VM
echo "== done: localhost/gleipnir-os:$VERSION"
} 2>&1 | tee "$LOG"
grep -q GATES-OK "$LOG" || { echo "FAILED (see $LOG)"; exit 1; }
