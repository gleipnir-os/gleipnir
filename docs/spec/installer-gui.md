# GleipnirOS internal-storage installer: graphical front-end

Status: implemented in 1.4.10; copy from the card, clone of the card's state and the games question in 1.4.11. Builds on `docs/spec/installer-ufs.md`: the graphical installer is a front-end to the
same `gleipnir-install` phases and never writes the disk by itself.

## Goal

Install GleipnirOS on the internal storage, or restore Android, from Game Mode on the Odin 3 Portal, with the
controller only. The same safety as the command line: two warnings, confirmations, bootloader digests checked before
and after.

## Decisions (agreed)

- **Offered at first boot, in Game Mode, right after the trigger calibration**, the same way: a user service in the
  game session (`gleipnir-installer.service`, `After=` the calibration, `DISPLAY=:0`, `GDK_BACKEND=x11`), started
  only when running from the microSD card and the internal storage is in the factory layout, and only until the
  user decides. First screen, three choices:
  - **Install on internal memory (UFS)** → the install screens below;
  - **Run from SD card this time** → closes; asks again on the next boot;
  - **Always run from SD card** → writes a marker (`~/.local/state/gleipnir/installer-declined`) and never asks again.
  In every case the installer stays available from a Desktop shortcut (copied once by user-tmpfiles, like the
  calibration shortcut). No Steam library entry is needed. Operated with the controller (D-pad/stick move focus,
  A selects, B goes back); touch also works.
- **Interface in English.**
- **No password:** many users do not know their user's password. The GUI runs the installer through `pkexec`,
  and a polkit rule lets the local user `armada` run **only** `/usr/bin/gleipnir-install` without a password
  (the same mechanism as the trigger calibrator, `50-gleipnir-trigger-cal.rules`); every other privileged action
  still asks. The two warnings and typed confirmations protect against accidents and wrong clicks. They do not
  protect against a compromised local account: a program running as the user could pass the words itself. Same
  model as the upstream Armada installer. The controller helper (below) is allowed the same way.
- **Confirmations are button sequences on the controller**, not typed words: each warning screen shows a
  sequence of 6 or more steps that mixes single buttons and combinations (for example A, Y, RT + D-pad Down, ...),
  and ticks off each step as it is done. A wrong button starts the sequence over. The two screens use different
  sequences, drawn at random each time, so nothing can be done from muscle memory. Only after both are complete
  does the GUI pass the command line's words (`INSTALL`/`RESTORE`, `ERASE ANDROID DATA`) as `--gui --confirm1 <w>
  --confirm2 <w>`. B is never part of a sequence: it is reserved for Cancel/Back.
- **The controller belongs to the installer while its window is open:** Steam reads the controller through
  InputPlumber's `deck-uhid` target, so grabbing the virtual pad does not help (seen in testing). A small root helper
  (`/usr/libexec/gleipnir/gleipnir-installer-pad`, through `pkexec`) stops InputPlumber, grabs the physical pad
  (`EVIOCGRAB`) and streams its buttons to the GUI. It starts InputPlumber again when the GUI closes its input, on a
  signal or an error, and a 180-second systemd timer, re-armed every minute, starts it again if the helper dies.
  Lost controller or 10 idle minutes close the window.
- **Toolkit:** Python with GTK, like the trigger calibration, which already runs this way in the game session at
  first boot (GTK 3 under gamescope with `GDK_BACKEND=x11`, proven on the device). GTK 3 unless there is a reason
  to switch.
- **Progress without percentages:** live counters that visibly grow, refreshed every second, plus a step
  indicator ("Step 3 of 5: Install GleipnirOS"). Copying from the card: "Copied X · from the card, about Y ·
  time"; with `--network`: MB downloaded, unpacked on the card, written, time.

## Screens

1. **Welcome:** if running from the internal storage, says "Boot from the microSD card to install or restore"
   and offers only the read-only check. Otherwise: what this does (GleipnirOS next to Android on the internal storage), what it never touches (the
   bootloader, Android's system), and the current state from `check`: device, layout (factory / GleipnirOS
   installed), free space. Buttons: Install, Restore Android (only when installed), Close. The text says the
   internal memory gets a copy of the system on this card, with the settings, Wi-Fi and Steam (no download; about
   5 minutes).
2. **Size (install):** Android's total share starts at 32 GB and moves in steps of 32 GB (- 32 / + 32), keeping at
   least 32 GB for Android and at least 32 GB for GleipnirOS, with a drawing of the disk (Android system, Android
   data, GleipnirOS) that updates as the choice changes; `plan` checks the choice before the warnings.
3. **Games (from 1.4.11):** after `plan`, from its `GAMES bytes=<B> fits=<0|1>` line. Under 200 MB: skipped. If
   they do not fit: "Your games stay on the card" (the size; settings, Wi-Fi and Steam are still copied; Back /
   Continue). If they fit: "Copy your games too?" with the size and the extra minutes (about 60 MB/s); Back /
   Don't copy / Copy games. Copy games adds `--games` to `finalize`.
4. **Warning 1:** the same text as the command line ("everything in Android will be erased ..."), a 10-second
   pause the user cannot skip (buttons pressed during it do not count, and the screen says so), then the first
   button sequence.
5. **Warning 2 (last check):** summary (Android total, Android data size, GleipnirOS size, "Android data:
   ERASED"), another 10-second pause, then the second sequence.
6. **Progress:** one row per phase (partition, format, install, finalize, verify) with state (waiting, running,
   done, failed); the live counters during install (from the download on); a details panel with the raw log
   (X shows or hides it; the log is also saved under `~/.local/state/gleipnir/`). The device must not sleep: every
   writing phase of the command line runs under a `systemd-inhibit` lock (sleep and idle), taken as root. No Cancel
   once the phases run.
7. **Done:** `INSTALL-OK`, what came along ("Your settings, Wi-Fi and Steam came along", games if copied), the
   bootloader digests before/after (equal), and the next steps: Android formats its
   data on its next start (or recovery: "Wipe data/factory reset"); to start GleipnirOS from the internal storage,
   boot menu, UEFI SOURCE = UFS.
8. **Failure:** which phase, the last lines of its log, the log file path, and that the bootloader was not touched
   (digests). Nothing is retried automatically.

Restore Android uses screens 4-8 with the restore texts (`RESTORE`, "GleipnirOS on the internal storage and
Android's data will be erased").

## What comes along

`finalize` clones the card's `/etc` and `/var` (see `installer-ufs.md`, step 7): the trigger calibration, saved
Wi-Fi networks and the user's home, with Steam updated and signed in. Tested: the first start from the internal
storage connects to Wi-Fi, does not ask for calibration, and opens Steam without an update or setup, still signed
in. The first-boot order (calibration, then installer) makes sure the calibration exists.

## How it drives the command line

- Runs each phase as `pkexec --disable-internal-agent /usr/bin/gleipnir-install <phase> ...` (allowed without a
  password by the rule above) and reads its output line by line.
- Success is the same marker as on the command line: `PHASE-OK` (and `INSTALL-OK` for verify). Anything else stops.
- The command line's own confirmations read from `/dev/tty`. For the graphical installer, `--gui --confirm1 <w>
  --confirm2 <w>` takes the two words as arguments and checks them exactly as the terminal does (no pause on its
  side; the 10-second pauses are in the GUI). Without the exact words it stops. (pkexec drops the environment, so
  arguments, not environment variables.)
- The progress counters come from a machine-readable line the command line prints once a second during `deploy`
  and `finalize`: `PROGRESS written=<B> downloaded=<B> elapsed=<s> card=<B> total=<B>`, so the numbers are the
  same in both front-ends.

## Look

Space-age 1970s ("mission control"): a cream panel with a thick dark-brown outline on a dark-brown background,
four stripes on top (orange, amber, yellow, teal), a geometric sans-serif, pill buttons with a thick outline
(orange for the main action, yellow when focused), the danger line as a white-on-red band. No emojis; large type
and targets readable at arm's length; focus always visible for the controller.

## Open questions

None for now. (The controller codes were read on the device: the helper reads the physical pad, `AYN Odin3 Portal
Gamepad`.)
