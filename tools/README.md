# tools/

Local build scripts. They run on the build Mac and do the work inside a Lima VM (aarch64), because GleipnirOS
is built natively for arm64 and the images are large.

| Script | What it does |
|---|---|
| `build-os.sh <version>` | Builds the UEFI bridge and the GleipnirOS image (`os/Containerfile`), then runs the release gates |
| `push.sh <version> [channel]` | Pushes the image to the registry and moves the channel tag (default `testing`) |
| `build-disk.sh <version>` | Builds a flashable microSD image (`.img.gz` + `.sha256`) from the published `:stable` image, which must be `<version>`; same steps as Armada's disk build, without the legacy `/KERNEL` and without any bootloader-flashing kit (`disk.toml`: builder settings). The image needs a microSD of 32 GB or more; the root grows to the whole card on first boot |
| `lima/gleipnir.yaml` | The build VM (system disk 20 GiB, separate `/work` disk; podman storage on `/work`) |

Logs go to a temporary file (not to a cloud-synced folder) and the path is printed at the start.
