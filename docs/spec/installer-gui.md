# GleipnirOS internal-storage installer: graphical front-end (1.4.6)

Status: draft for review. Builds on `docs/spec/installer-ufs.md`: the graphical installer is a front-end to the
same `gleipnir-install` phases and never writes the disk by itself.

## Goal

Install GleipnirOS on the internal storage, or restore Android, from Game Mode on the Odin 3 Portal, with the
controller only. The same safety as the command line: two warnings, typed confirmations, bootloader digests checked
before and after.

## Decisions (agreed)

- **Offered at first boot, in Game Mode, right after the trigger calibration**, the same way: a user service in the
  game session (`gleipnir-installer.service`, `After=` the calibration, `DISPLAY=:0`, `GDK_BACKEND=x11`), started
  only when running from the microSD card and the internal storage is in the factory layout, and only until the
  user decides. First screen, three choices:
  - **Install on internal memory (UFS)** → the install screens below;
  - **Run from SD card this time** → closes; asks again on the next boot;
  - **Always run from SD card** → writes a marker (`/var/lib/gleipnir/installer-declined`) and never asks again.
  In every case the installer stays available from a Desktop shortcut (copied once by user-tmpfiles, like the
  calibration shortcut). No Steam library entry is needed. Operated with the controller (D-pad/stick move focus,
  A selects, B goes back); touch also works.
- **Interface in English.**
- **No password:** many users do not know their user's password. The GUI runs the installer through `pkexec`,
  and a polkit rule lets the local user `armada` run **only** `/usr/bin/gleipnir-install` without a password
  (the same mechanism as the trigger calibrator, `50-gleipnir-trigger-cal.rules`); every other privileged action
  still asks. The two warnings and typed confirmations protect against accidents and wrong clicks. They do not
  protect against a compromised local account: a program running as the user could pass the words itself. Same
  model as the upstream Armada installer.
- **Confirmations are button sequences on the controller**, not typed words: each warning screen shows a
  sequence of 6 or more steps that mixes single buttons and combinations (for example A, Y, RT + D-pad Down, ...),
  and ticks off each step as it is done. A wrong button starts the sequence over. The two screens use different
  sequences, drawn at random each time, so nothing can be done from muscle memory. Only after both are complete
  does the GUI pass the command line's words (`INSTALL`/`RESTORE`, `ERASE ANDROID DATA`) to `--confirmed-by-gui`.
- **The controller belongs to the installer while its window is open:** it takes the virtual gamepad for itself
  (`EVIOCGRAB`, as the user, no root), so Steam behind it receives nothing (no game starts by accident). The
  kernel releases it when the window closes, even if the installer crashes. InputPlumber keeps running. Quit is a
  button in the installer.
- **Toolkit:** Python with GTK, like the trigger calibration, which already runs this way in the game session at
  first boot (GTK 3 under gamescope with `GDK_BACKEND=x11`, proven on the device). GTK 3 unless there is a reason
  to switch.
- **Progress without percentages:** live counters that visibly grow (MB written, MB downloaded, elapsed time),
  refreshed every second, plus a step indicator ("Step 3 of 6: Installing").

## Screens

1. **Welcome:** if running from the internal storage, says "Boot from the microSD card to install or restore"
   and offers only the read-only check. Otherwise: what this does (GleipnirOS next to Android on the internal storage), what it never touches (the
   bootloader, Android's system), and the current state from `check`: device, layout (factory / GleipnirOS
   installed), free space, network. Buttons: Install, Restore Android (only when installed), Quit.
2. **Size (install):** Android's total share starts at 32 GB and moves in steps of 32 GB (- 32 / + 32), keeping at
   least 32 GB for Android and at least 32 GB for GleipnirOS, with a drawing of the disk (Android system, Android
   data, GleipnirOS) that updates as the choice changes; `plan` checks the choice before the warnings.
3. **Warning 1:** the same text as the command line ("everything in Android will be erased ..."), a 10-second
   pause the user cannot skip, then a text field: type `INSTALL`.
4. **Warning 2 (last check):** summary (Android total, Android data size, GleipnirOS size, "Android data:
   ERASED"), another 10-second pause, then type `ERASE ANDROID DATA`.
5. **Progress:** one row per phase (partition, format, install, finalize, verify) with state (waiting, running,
   done, failed); the live counters during install (from the download on); a details panel with the raw log
   (X shows or hides it; the log is also saved under `~/.local/state/gleipnir/`). The device must not sleep: every
   writing phase of the command line runs under a `systemd-inhibit` lock (sleep and idle), taken as root. No Cancel
   once the phases run.
6. **Done:** `INSTALL-OK`, the bootloader digests before/after (equal), and the next steps: Android formats its
   data on its next start (or recovery: "Wipe data/factory reset"); to start GleipnirOS from the internal storage,
   boot menu, UEFI SOURCE = UFS.
7. **Failure:** which phase, the last lines of its log, the log file path, and that the bootloader was not touched
   (digests). Nothing is retried automatically.

Restore Android uses screens 3-7 with the restore texts (`RESTORE`, "GleipnirOS on the internal storage and
Android's data will be erased").

## Trigger calibration

The calibration made on the card (`/etc/armada/input-calibration.json` and the marker
`/var/lib/gleipnir/triggers-calibrated`) is copied into the internal install by `finalize` (from 1.4.6), so the
internal install does not ask again. The first-boot order (calibration, then installer) makes sure it exists.

## How it drives the command line

- Runs each phase as `pkexec --disable-internal-agent /usr/bin/gleipnir-install <phase> ...` (allowed without a
  password by the rule above) and reads its output line by line.
- Success is the same marker as on the command line: `PHASE-OK` (and `INSTALL-OK` for verify). Anything else stops.
- The command line's own confirmations read from `/dev/tty`. For the graphical installer, `gleipnir-install` gets
  a `--confirmed-by-gui` mode that takes the two typed words as arguments and checks them exactly as the terminal
  does (no pause on its side; the 10-second pauses are in the GUI). Without the exact words it stops. (pkexec
  drops the environment, so arguments, not environment variables.)
- The progress counters come from a machine-readable line the command line prints during install
  (`PROGRESS written=<bytes> downloaded=<bytes> elapsed=<s>`), added in 1.4.6, so the numbers are the same in
  both front-ends.

## Look

Space-age 1970s ("mission control"): a cream panel with a thick dark-brown outline on a dark-brown background,
four stripes on top (orange, amber, yellow, teal), a geometric sans-serif, pill buttons with a thick outline
(orange for the main action, yellow when focused), the danger line as a white-on-red band. No emojis; large type
and targets readable at arm's length; focus always visible for the controller.

## Open questions

1. The virtual gamepad's device name and the button/axis codes (A, B, X, Y, D-pad, LT, RT, LB, RB, Start,
   Select): read on the device (read-only), then fixed in the code.
