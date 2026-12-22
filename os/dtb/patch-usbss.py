#!/usr/bin/env python3
"""GleipnirOS: add qcom,usbss = <&wcd_usbss> to the WCD939x audio-codec node of an Armada DTB (fixes the 3.5 mm
jack on the Odin 3 Portal: the jack goes through the USBSS analog switch). Upstream fix: one line in the DTS.
Usage: patch-usbss.py in.dtb out.dtb. Exits 0 without changes (copies) if the property is already there."""
import re, shutil, subprocess, sys
src, dst = sys.argv[1], sys.argv[2]
dts = subprocess.run(["dtc", "-q", "-I", "dtb", "-O", "dts", src], check=True, capture_output=True, text=True).stdout
path, found, maxph = [], {}, 0
for line in dts.splitlines():
    s = line.strip()
    m = re.match(r'^(?:[\w,.-]+:\s*)?([\w,.@+-]+|/)\s*\{$', s)
    if m:
        path.append(m.group(1)); continue
    if s == "};":
        path.pop(); continue
    full = "/" + "/".join(p for p in path if p != "/")
    if 'compatible = "qcom,wcd9395-usbss"' in s or 'compatible = "qcom,wcd9390-usbss"' in s: found["usbss"] = full
    if re.search(r'compatible = "qcom,wcd939\d-codec"', s): found["codec"] = full
    m = re.search(r'phandle = <(0x[0-9a-f]+)>', s)
    if m: maxph = max(maxph, int(m.group(1), 16))
print("usbss:", found.get("usbss")); print("codec:", found.get("codec"))
if "usbss" not in found or "codec" not in found: sys.exit("GLEIPNIR: usbss or codec node not found")
get = lambda node, prop: subprocess.run(["fdtget", "-t", "x", src, node, prop], capture_output=True, text=True)
shutil.copyfile(src, dst)
if get(found["codec"], "qcom,usbss").returncode == 0:
    print("qcom,usbss already present upstream; no change"); sys.exit(0)
r = get(found["usbss"], "phandle")
ph = int(r.stdout.split()[0], 16) if r.returncode == 0 else maxph + 1
if r.returncode != 0:
    subprocess.run(["fdtput", "-t", "x", dst, found["usbss"], "phandle", hex(ph)], check=True)
subprocess.run(["fdtput", "-t", "x", dst, found["codec"], "qcom,usbss", hex(ph)], check=True)
out = subprocess.run(["fdtget", "-t", "x", dst, found["codec"], "qcom,usbss"], check=True, capture_output=True, text=True).stdout.strip()
print(f"patched: {found['codec']} qcom,usbss = <{out}> (usbss phandle {hex(ph)})")
