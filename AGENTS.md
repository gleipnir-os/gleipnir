# AGENTS.md: rules for anyone working on this repository (people and AI assistants)

## What this project is
Gleipnir builds GleipnirOS (a derived bootc image of Armada OS) and its installer/recovery for AYN SM8750 handhelds. Read `README.md` first, then `docs/decisions.md` (newest entries win).

## Hard rules
1. **No third-party proprietary bytes in this repository.** The GleipnirOS image inherits Armada's files (including firmware) for the proof of concept; public redistribution needs written approval (see `docs/decisions.md`, 2026-12-18). Never add Valve/SteamOS files.
2. **Minimal surface.** The image must not contain anything that can write the bootloader, firmware, partitions, the ESP/GPT, EFI variables, or switch the device to another image (the only exception: the update hooks may move between tags of `ghcr.io/gleipnir-os/gleipnir-os`, enforced by `os/rootfs/usr/lib/gleipnir/update-lib` and a build test). Remove it; if something calls it, replace it with a dummy marked `GLEIPNIR-DUMMY`; add a build gate so it cannot come back.
3. **Never write to the bootloader partitions** (`abl_*`, `xbl_*` and the other boot firmware) or to Android's own partitions (only `userdata` may be recreated, by the explicit Restore/Repartition flows). Every device test records SHA-256 of `abl_*`, `xbl_*` and the GPT before and after.
4. **Anything that touches storage must be reversible or confirmed:** back up the GPT before any write, refuse unknown devices, and ask twice before destructive actions.
5. **No personal names or personal data** anywhere: code, configs, hostnames, packages, logs or build metadata. Commits use the repository-local identity "Gleipnir Maintainers".
6. **Third-party code** comes in only with its license and origin recorded next to it.
7. **The base image is pinned by digest.** Moving to a new Armada release is a deliberate, tested change.

## Conventions
- English for code, comments, docs and commit messages.
- Shell scripts: `set -euo pipefail`, read-only by default, a `--dry-run` where it makes sense.
- Every change to the boot path documents how to roll it back.
- Builds run locally with `tools/` (never tee logs into cloud-synced folders); only maintainers push images.
- Decisions go in `docs/decisions.md` (date, decision, reason). Do not rewrite old entries; add new ones.
