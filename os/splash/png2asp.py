#!/usr/bin/env python3
"""Convert an 8-bit RGBA, non-interlaced PNG into Armada's splash format (.asp).

ASP1 layout: b"ASP1", uint32 LE width, uint32 LE height, then width*height RGBA pixels (row-major).
Pure standard library so it runs in a minimal build container.
usage: png2asp.py in.png out.asp
"""
import struct, sys, zlib

def read_png(path):
    data = open(path, "rb").read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        sys.exit("not a PNG")
    pos, idat, hdr = 8, b"", None
    while pos < len(data):
        n, typ = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + n]
        if typ == b"IHDR":
            hdr = struct.unpack(">IIBBBBB", body)
        elif typ == b"IDAT":
            idat += body
        pos += 12 + n
    w, h, depth, ctype, _, _, interlace = hdr
    if depth != 8 or ctype != 6 or interlace != 0:
        sys.exit("need 8-bit RGBA non-interlaced PNG")
    raw, bpp, stride = zlib.decompress(idat), 4, w * 4
    out, prev, i = bytearray(), bytearray(stride), 0
    for _ in range(h):
        f = raw[i]; line = bytearray(raw[i + 1:i + 1 + stride]); i += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if f == 1: line[x] = (line[x] + a) & 255
            elif f == 2: line[x] = (line[x] + b) & 255
            elif f == 3: line[x] = (line[x] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c; pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        out += line; prev = line
    return w, h, bytes(out)

w, h, px = read_png(sys.argv[1])
open(sys.argv[2], "wb").write(b"ASP1" + struct.pack("<II", w, h) + px)
print(f"asp: {w}x{h}, {12 + len(px)} bytes")
