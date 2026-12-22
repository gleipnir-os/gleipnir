#!/bin/bash
# Build a flashable microSD image (.img.gz) of a published GleipnirOS version.
#   tools/build-disk.sh <version>        e.g. tools/build-disk.sh 1.4.1
# The disk is built from ghcr.io/gleipnir-os/gleipnir-os:stable, so the card follows the stable channel;
# the script refuses to run unless :stable is exactly <version>.
# Same sequence as Armada's own disk build (armada-os/armada: Justfile `disk`, post_process/finalize-armada-image.sh,
# GPL), minus the parts we never ship: no /KERNEL for the old Android-style ABL and no ABL flashing kit.
#   1. bootc-image-builder (pinned) -> raw disk: FAT (ESP), ext4 /boot, btrfs root
#   2. finalize: drop the builder's EFI files, mirror the BLS entries with the image's own armada-efi-update,
#      add our bridge (sha256 checked against os/bridge/bridge.lock) and device trees, label the FAT "ARMADA",
#      convert GPT to MBR (cards larger than the image; Android rejects a stranded backup GPT)
#   3. checks on the finished disk, then gzip (balenaEtcher flashes .img.gz directly) and sha256
# Output: $GLEIPNIR_IMAGES (default /Volumes/Amarelo/imagens, shared with the VM). Nothing is pushed anywhere.
set -euo pipefail
VERSION="${1:?usage: tools/build-disk.sh <version>}"
source "$(dirname "$0")/lib.sh"
IMAGES="${GLEIPNIR_IMAGES:-/Volumes/Amarelo/imagens}"
LOCK="$(sed -n 's/^sha256=//p' "$REPO/os/bridge/bridge.lock")"
log_start
{
echo "== build-disk $VERSION $(date)"
vm_up
limactl shell "$VM" -- bash -c "sudo rm -rf $WORK-disk && mkdir -p $WORK-disk"
limactl copy "$REPO/tools/disk.toml" "$VM:$WORK-disk/disk.toml"
limactl shell "$VM" env VERSION="$VERSION" REGISTRY="$REGISTRY" D="$WORK-disk" IMAGES="$IMAGES" LOCK="$LOCK" bash -s <<'VM'
set -euo pipefail
BIB=quay.io/centos-bootc/bootc-image-builder@sha256:2b52843ea2bfda73b0a08d97e76b734393b1d3a804681b9fabb26723bd3a2f0b
REF="$REGISTRY:stable"
OUT="$IMAGES/gleipnir-os-$VERSION-odin3portal.img.gz"
cd "$D"
echo "-- preflight"
[[ "$LOCK" =~ ^[0-9a-f]{64}$ ]] || { echo "bridge.lock has no sha256"; exit 1; }
[ -d "$IMAGES" ] && [ -w "$IMAGES" ] || { echo "$IMAGES is not writable from the VM"; exit 1; }
[ ! -e "$OUT" ] || { echo "$OUT already exists; move it away first"; exit 1; }
avail=$(df -B1G --output=avail /work | tail -1); [ "$avail" -ge 30 ] || { echo "need 30 GiB free on /work (have ${avail}G)"; exit 1; }
# The registry's manifest digest is the reference; :stable must be exactly <version>.
DIGEST=$(skopeo inspect --format '{{.Digest}}' "docker://$REF")
[ "$DIGEST" = "$(skopeo inspect --format '{{.Digest}}' "docker://$REGISTRY:$VERSION")" ] \
  || { echo ":stable is not $VERSION; publish and promote it first"; exit 1; }
[ "$(skopeo inspect --format '{{index .Labels "org.opencontainers.image.version"}}' "docker://$REF")" = "$VERSION" ] \
  || { echo "version label of :stable is not $VERSION"; exit 1; }
echo "source: $REF = $DIGEST ($VERSION)"

echo "-- bootc-image-builder"
# The builder expects the image in /var/lib/containers/storage, and podman refuses a store whose database was
# created under another path. So the image is pulled into a dedicated store on /work that is bind-mounted at
# /var/lib/containers/storage (the build VM's system disk is too small to hold it there).
BS=/work/gleipnir-bib-storage; VLS=/var/lib/containers/storage
sudo mkdir -p "$BS" "$VLS"
! mountpoint -q "$VLS" || { echo "$VLS is already a mount point; unmount it by hand after checking"; exit 1; }
# Only an empty tmp/ (created by podman) may be hidden by the mount; anything else means it is in use.
[ -z "$(sudo find "$VLS" -mindepth 1 ! \( -path "$VLS/tmp" -type d -empty \) -print -quit)" ] \
  || { echo "$VLS is not empty; refusing to mount over it"; sudo ls -la "$VLS"; exit 1; }
sudo mount --bind "$BS" "$VLS"
bibclean() { sudo umount "$VLS" 2>/dev/null || true; }
trap bibclean EXIT
P=(sudo podman --root "$VLS" --runroot /run/gleipnir-bib)
"${P[@]}" pull -q "$REF" >/dev/null
LOCAL=$("${P[@]}" image inspect "$REF" --format '{{.Digest}}')
echo "builder store: $BS (local digest $LOCAL)"
# The store holds images only (no containers), so its podman database can be dropped: each podman that opens it
# (ours here, the builder's inside its container) recreates one with its own paths instead of refusing a mismatch.
dropdb() { sudo rm -rf "$VLS/libpod"; }
dropdb
sudo rm -rf /var/tmp/podman[0-9]* /var/tmp/buildah-cache-[0-9]* || true
mkdir -p out
sudo podman run --rm --privileged --pull=newer --net=host --platform linux/arm64 \
  --security-opt label=type:unconfined_t --security-opt apparmor=unconfined --cap-add=CAP_MKNOD \
  -v "$D/disk.toml:/config.toml:ro" -v "$D/out:/output" -v "$VLS:$VLS" \
  "$BIB" --type raw --use-librepo=True --rootfs=btrfs --target-arch arm64 "$REF" </dev/null
RAW="$D/out/image/disk.raw"; sudo test -s "$RAW"

echo "-- finalize"
M="$D/mnt"; mkdir -p "$M/esp" "$M/boot" "$M/root"
LOOP=$(sudo losetup -fP --show "$RAW")
cleanup() { sudo umount "$M/esp" "$M/boot" "$M/root" 2>/dev/null || true; sudo losetup -d "$LOOP" 2>/dev/null || true; bibclean; }
trap cleanup EXIT
sleep 1
[ "$(sudo blkid -s TYPE -o value "${LOOP}p1")" = vfat ] || { echo "p1 is not vfat; builder layout changed"; sudo blkid "$LOOP"*; exit 1; }
sudo mount "${LOOP}p1" "$M/esp"
sudo mount -o ro "${LOOP}p2" "$M/boot"
sudo mount -o ro,subvol=root "${LOOP}p3" "$M/root"
mapfile -t deps < <(sudo find "$M/root/ostree/deploy/default/deploy" -mindepth 1 -maxdepth 1 -type d)
[ "${#deps[@]}" -eq 1 ] || { echo "expected one deployment, got ${#deps[@]}"; exit 1; }
DEP=${deps[0]}; U="$DEP/usr"
sudo rm -rf "$M/esp/EFI"
sudo env ESP="$M/esp" BOOTROOT="$M/boot" SYSROOT="$M/root" ARGS_FILE="$U/lib/armada/bootimg-args" \
  "$U/libexec/armada/armada-efi-update"
[ "$(sudo sha256sum "$U/lib/gleipnir/BOOTAA64.EFI" | cut -d' ' -f1)" = "$LOCK" ] || { echo "bridge in the image is not the pinned one"; exit 1; }
sudo mkdir -p "$M/esp/EFI/BOOT" "$M/esp/EFI/gleipnir/dtbs"
sudo cp "$U/lib/gleipnir/BOOTAA64.EFI" "$M/esp/EFI/BOOT/BOOTAA64.EFI"
for f in "$U"/lib/gleipnir/dtbs/*.dtb; do sudo cp "$f" "$M/esp/EFI/gleipnir/dtbs/"; done
sudo sync

echo "-- checks"
fail() { echo "CHECK FAILED: $*"; exit 1; }
bad=$(sudo find "$M/esp" \( -iname 'KERNEL' -o -iname '*abl*' -o -iname '*.elf' -o -iname '*.mbn' -o -iname 'openabl' \) -print)
[ -z "$bad" ] || fail "flashing material on the FAT: $bad"
efi=$(cd "$M/esp" && sudo find EFI -type f | sort | tr '\n' ' ')
case "$efi" in "EFI/BOOT/BOOTAA64.EFI EFI/gleipnir/dtbs/"*) ;; *) fail "unexpected EFI files: $efi";; esac
for f in $efi; do case "$f" in EFI/BOOT/BOOTAA64.EFI|EFI/gleipnir/dtbs/*.dtb) ;; *) fail "unexpected $f";; esac; done
[ "$(sudo sha256sum "$M/esp/EFI/BOOT/BOOTAA64.EFI" | cut -d' ' -f1)" = "$LOCK" ] || fail "bridge sha on the FAT"
sudo grep -aq 'qcom,usbss' "$M/esp/EFI/gleipnir/dtbs/cq8725s-ayn-odin3portal.dtb" || fail "Odin 3 Portal DTB without qcom,usbss"
mapfile -t ents < <(sudo find "$M/esp/loader/entries" -name '*.conf')
[ "${#ents[@]}" -eq 1 ] || fail "expected one BLS entry on the FAT, got ${#ents[@]}"
ost=$(sudo sed -n 's/^options .*ostree=\([^ ]*\).*/\1/p' "${ents[0]}")
[ "$(sudo realpath -e "$M/root$ost")" = "$(sudo realpath -e "$DEP")" ] || fail "BLS entry does not point at the deployment"
sudo grep -q "^container-image-reference=ostree-unverified-registry:$REF$" "$DEP.origin" || { sudo cat "$DEP.origin"; fail "origin is not $REF"; }
commit=$(basename "$DEP"); commit=${commit%.*}
dropdb
md=$("${P[@]}" run --rm -v "$M/root/ostree/repo:/repo:ro" "$REF" ostree --repo=/repo show "$commit" --print-metadata-key=ostree.manifest-digest </dev/null | tr -d "'")
echo "deployed manifest digest: $md"
[ "$md" = "$DIGEST" ] || [ "$md" = "$LOCAL" ] || fail "deployed digest $md is neither $DIGEST (registry) nor $LOCAL (local)"
pn=$(sudo grep "^PRETTY_NAME=\"GleipnirOS " "$U/lib/os-release" || true)   # 1.4.1 and 1.4.2+ name formats
grep -qwF -- "$VERSION" <<<"$pn" || fail "os-release: $pn"
[ "$(sudo head -c 4 "$U/share/armada/splash/splash.asp")" = ASP1 ] || fail "splash"
sudo test ! -e "$M/root/ostree/deploy/default/var/lib/gleipnir/triggers-calibrated" || fail "calibration marker present"
sudo umount "$M/esp" "$M/boot" "$M/root"
sudo fatlabel "${LOOP}p1" ARMADA
[ "$(sudo blkid -s LABEL -o value "${LOOP}p1")" = ARMADA ] || fail "FAT label"

echo "-- GPT to MBR"
TABLE=$(sudo sfdisk -J "$LOOP")
mapfile -t P < <(jq -r '.partitiontable.partitions[] | "\(.start) \(.size)"' <<<"$TABLE")
[ "${#P[@]}" -eq 3 ] || fail "expected 3 partitions"
read -r S1 Z1 <<<"${P[0]}"; read -r S2 Z2 <<<"${P[1]}"; read -r S3 Z3 <<<"${P[2]}"
SECT=$(sudo blockdev --getsz "$LOOP")
[ "$(jq -r '.partitiontable.sectorsize // 512' <<<"$TABLE")" = 512 ] || fail "sector size"
[ "$S1" -ge 34 ] || fail "p1 inside the primary GPT"
[ "$((S3 + Z3))" -le "$((SECT - 33))" ] || fail "p3 inside the backup GPT"
sudo dd if=/dev/zero of="$LOOP" bs=512 seek=1 count=33 conv=notrunc status=none
sudo dd if=/dev/zero of="$LOOP" bs=512 seek=$((SECT - 33)) count=33 conv=notrunc status=none
printf '%s,%s,c,*\n%s,%s,da\n%s,%s,da\n' "$S1" "$Z1" "$S2" "$Z2" "$S3" "$Z3" | sudo sfdisk -q --label dos "$LOOP"
sudo sfdisk -J "$LOOP" | jq -e '.partitiontable.label=="dos" and (.partitiontable.partitions|length)==3' >/dev/null || fail "MBR"
sudo losetup -d "$LOOP"; bibclean; trap - EXIT

echo "-- compress"
if command -v pigz >/dev/null; then Z=(pigz -6 -p "$(nproc)"); else Z=(gzip -6); fi
# shellcheck disable=SC2024  # read as root, write the result as the VM user into the shared folder
sudo "${Z[@]}" -c "$RAW" > "$OUT.part"
mv "$OUT.part" "$OUT"
( cd "$IMAGES" && sha256sum "$(basename "$OUT")" > "$(basename "$OUT").sha256" )
sudo rm -rf "$D/out"
ls -la "$OUT" "$OUT.sha256"; cat "$OUT.sha256"
echo "DISK-OK"
VM
echo "== done"
} 2>&1 | tee "$LOG"
grep -q DISK-OK "$LOG" || { echo "FAILED (see $LOG)"; exit 1; }
