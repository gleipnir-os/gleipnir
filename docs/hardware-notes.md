# Hardware notes

What we learned on the device, so nobody walks the same path twice. Facts here were checked on an
Odin 3 Portal running GleipnirOS; say so when something is only known from another project.

**Rule:** before marking anything "works", "missing" or "known issue", check it on the device and in
its logs. A reference project's code is a map, not proof.

## Gyroscope and accelerometer (Odin 3 Portal)

Status (2026-12-29): the sensors work and InputPlumber already presents a Steam Deck controller; whether Steam shows motion is still to be checked.

How Armada reads them:

1. `armada-ssc` (`/usr/libexec/armada/armada-ssc`) takes `/usr/share/armada/ssc/<ARMADA_DEVICE_ID>/`
   (for the Portal, `ayn-odin-3-portal`: sensor registry and configs captured from the device's
   Android, see its `SOURCE` file), copies it to `/run/armada/ssc`, and starts `hexagonrpcd`
   on `/dev/fastrpc-adsp-secure` (the only FastRPC node this kernel exposes for the ADSP).
2. InputPlumber (0.83) opens the sensors through the same node (Qualcomm SSC driver). Its log shows
   `SSC sensors opened` and `Gyro bias learned`; it turns them off and on around sleep.
3. The Portal profile (`/usr/share/inputplumber/devices/50-ayn_odin3portal.yaml`) declares the IMU
   source and lists `target_devices: [xbox-elite]`, but that is not what runs: on the device the
   gamepad target is `deck-uhid` ("Valve Steam Deck Controller"), which does carry motion. Check the
   live target over D-Bus (`TargetDevices`, then each object's `DeviceType`), not the YAML.

Open points:

- Check in Steam (controller test, and a game with gyro) whether motion arrives; if not, check the IMU capabilities InputPlumber reports.
- The Portal profile uses the Odin 3 mount matrix; the Portal panel is mounted differently, so the
  axes need checking once Steam sees the gyro.
- Accelerometer values above about 2 g are clamped (log warning).

Not needed for this: the `adsprpcd`/`libssc` stack used by other Linux ports of this device.

## Wi-Fi and Bluetooth addresses

Every Portal seen so far uses `00:03:7F:36:99:78` (Bluetooth) and `00:03:7F:78:99:36` (Wi-Fi): fixed
values, not derived from the SoC serial number. Two devices in the same place clash. A fix exists:
derive both from `/sys/devices/soc0/serial_number` with a udev rule (Wi-Fi interface here is
`wlp1s0`, driver `ath12k_wifi7_pci`).

## Suspend (s2idle, kernel 7.2.6)

Measured on battery over 49 h (2026-12-24 to 2026-12-26): about 15 mA on average (14–17 mA given the
1 % gauge resolution), roughly 4 % of the battery per day. Eight suspends in a row, no failure, no
spurious wakeup. `cxsd` (CX collapse) and `ddr` (self-refresh) cover the whole sleep; `aosd` (the
deepest state) never ticks, which is expected with this kernel. The battery gauge recalibrates its
full charge from time to time (7.84 → 8.18 → 8.44 Ah seen), so percentages drift a little.
