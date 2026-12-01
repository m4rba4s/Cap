import os
import struct
import sys

CONTAINERS = {"moov", "trak", "mdia", "minf", "stbl", "moof", "traf", "mvex", "edts"}


def walk(b, off, end, depth, out):
    while off + 8 <= end:
        size, typ = struct.unpack(">I4s", b[off:off + 8])
        typ = typ.decode("latin1")
        hdr = 8
        if size == 1:
            size = struct.unpack(">Q", b[off + 8:off + 16])[0]
            hdr = 16
        if size == 0:
            size = end - off
        if size < 8:
            out.append("  " * depth + f"{typ} bad size {size}")
            return
        trunc = off + size > len(b)
        info = ""
        body = off + hdr
        if typ == "mdhd":
            v = b[body]
            if v == 1:
                ts, dur = struct.unpack(">IQ", b[body + 20:body + 32])
            else:
                ts, dur = struct.unpack(">II", b[body + 12:body + 20])
            info = f" timescale={ts} duration={dur} ({dur / ts if ts else 0:.3f}s)"
        elif typ == "stsz":
            count = struct.unpack(">I", b[body + 8:body + 12])[0]
            info = f" samples={count}"
        elif typ == "tfdt":
            v = b[body]
            t = struct.unpack(">Q", b[body + 4:body + 12])[0] if v == 1 else struct.unpack(">I", b[body + 4:body + 8])[0]
            info = f" base={t}"
        elif typ == "trun":
            flags = struct.unpack(">I", b[body:body + 4])[0] & 0xFFFFFF
            n = struct.unpack(">I", b[body + 4:body + 8])[0]
            q = body + 8 + (4 if flags & 1 else 0) + (4 if flags & 4 else 0)
            durs = []
            for _ in range(n):
                if q + 4 > len(b):
                    break
                if flags & 0x100:
                    durs.append(struct.unpack(">I", b[q:q + 4])[0])
                    q += 4
                for bit in (0x200, 0x400, 0x800):
                    if flags & bit:
                        q += 4
            info = f" samples={n} sum_duration={sum(durs)} last={durs[-3:]}"
        out.append("  " * depth + f"{off} {typ} {size}{' TRUNCATED' if trunc else ''}{info}")
        if typ in CONTAINERS and not trunc:
            walk(b, body, off + size, depth + 1, out)
        if trunc:
            return
        off += size


for root in sys.argv[1:]:
    for dirpath, _, files in os.walk(root):
        for name in sorted(files):
            if not (name.endswith(".mp4") or ".m4s" in name):
                continue
            path = os.path.join(dirpath, name)
            data = open(path, "rb").read()
            print(f"== {path} bytes={len(data)}")
            lines = []
            walk(data, 0, len(data), 1, lines)
            print("\n".join(lines))
