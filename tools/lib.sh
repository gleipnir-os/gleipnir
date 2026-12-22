# shellcheck shell=bash disable=SC2034
# (sourced library: its variables are used by the scripts that source it)
# Shared by the tools/ scripts. Runs on the build Mac; the work happens in the Lima VM (aarch64).
# Override with environment variables if your setup differs.
VM="${GLEIPNIR_VM:-gleipnir}"
export LIMA_HOME="${GLEIPNIR_LIMA_HOME:-/Volumes/Amarelo/lima}"
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REGISTRY="${GLEIPNIR_REGISTRY:-ghcr.io/gleipnir-os/gleipnir-os}"
WORK=/work/gleipnir-build
[ -d "$LIMA_HOME" ] || { echo "ABORT: $LIMA_HOME not found (external disk not mounted?)"; exit 1; }
command -v limactl >/dev/null || { echo "ABORT: limactl not found (brew install lima)"; exit 1; }
vm_up() { limactl list "$VM" 2>/dev/null | grep -q Running || limactl start --tty=false "$VM"; }
log_start() { LOG="$(mktemp -t gleipnir)"; echo "log: $LOG"; }   # never tee straight into a cloud-synced folder
