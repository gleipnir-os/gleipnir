#!/bin/bash
# Push a locally built image to the GleipnirOS registry (public package on GHCR).
#   tools/push.sh <version> [channel]     e.g. tools/push.sh 1.2 testing
# Pushes <registry>:<version> and moves <registry>:<channel> (default: testing) to it. Devices follow a channel.
# One-time setup in the VM: sudo podman login ghcr.io  (token with write:packages; never stored in this repo).
set -euo pipefail
VERSION="${1:?usage: tools/push.sh <version> [channel]}"; CHANNEL="${2:-testing}"
source "$(dirname "$0")/lib.sh"
log_start
{
echo "== push $VERSION -> $REGISTRY ($CHANNEL) $(date)"
vm_up
limactl shell "$VM" env I="localhost/gleipnir-os:$VERSION" R="$REGISTRY" V="$VERSION" C="$CHANNEL" bash -s <<'VM'
set -euo pipefail
sudo podman image exists "$I"
sudo podman push "$I" "docker://$R:$V" </dev/null
sudo podman push "$I" "docker://$R:$C" </dev/null
sudo skopeo inspect "docker://$R:$V" | jq -r '"digest: \(.Digest)"'
echo PUSH-OK
VM
} 2>&1 | tee "$LOG"
grep -q PUSH-OK "$LOG" || { echo "FAILED (see $LOG)"; exit 1; }
