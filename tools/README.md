# tools/

Local build scripts. They run on the build Mac and do the work inside a Lima VM (aarch64), because GleipnirOS
is built natively for arm64 and the images are large.

| Script | What it does |
|---|---|
| `build-os.sh <version>` | Builds the UEFI bridge and the GleipnirOS image (`os/Containerfile`), then runs the release gates |
| `push.sh <version> [channel]` | Pushes the image to the registry and moves the channel tag (default `testing`) |
| `lima/gleipnir.yaml` | The build VM (system disk 20 GiB, separate `/work` disk; podman storage on `/work`) |

Planned: `build-disk.sh` (flashable microSD image: bootc-image-builder + our finalize step: bridge and DTB on the
ESP, never any bootloader-flashing kit).

Logs go to a temporary file (not to a cloud-synced folder) and the path is printed at the start.
