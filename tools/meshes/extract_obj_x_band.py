#!/usr/bin/env python3
"""Cut the part of an OBJ tile that lies in an x band and move it sideways.

Made for the tram tiles: the double-track tile holds two tracks side by side (centres at x = -1.2 and
+1.2). Keeping the faces of one track (e.g. --min -2 --max 0) and shifting them by --shift 1.2 gives a
single-track tile centred on x = 0, with the same rail profile, texture mapping and length slices.

Only faces whose vertices all lie inside [min, max] are kept. Vertices, UVs and normals are
renumbered so the file holds only what the kept faces use. Objects and material lines are kept for
groups that still have faces; comments and mtllib stay as they are.

Usage: extract_obj_x_band.py IN.obj OUT.obj --min -2 --max 0 [--shift 1.2]
"""
import argparse
import sys


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("source")
    parser.add_argument("target")
    parser.add_argument("--min", type=float, required=True, dest="x_min")
    parser.add_argument("--max", type=float, required=True, dest="x_max")
    parser.add_argument("--shift", type=float, default=0.0)
    args = parser.parse_args()

    with open(args.source, encoding="utf-8") as handle:
        lines = handle.read().splitlines()
    positions = [[float(x) for x in l.split()[1:4]] for l in lines if l.startswith("v ")]
    uvs = [l for l in lines if l.startswith("vt ")]
    normals = [l for l in lines if l.startswith("vn ")]

    # New index (1-based) per old index, in first-use order.
    v_map: dict[int, int] = {}
    t_map: dict[int, int] = {}
    n_map: dict[int, int] = {}

    def remap(table: dict[int, int], old: str) -> str:
        if old == "":
            return ""
        index = int(old)
        if index not in table:
            table[index] = len(table) + 1
        return str(table[index])

    header: list[str] = []
    body: list[str] = []
    pending: list[str] = []  # o / usemtl / s lines waiting for their group's first kept face
    started = False
    kept = 0
    for line in lines:
        if line.startswith(("v ", "vt ", "vn ")):
            started = True
            continue
        if not started and not line.startswith(("o ", "g ", "usemtl ", "s ", "f ")):
            header.append(line)
            continue
        started = True
        if line.startswith(("o ", "g ")):
            pending = [line]
        elif line.startswith(("usemtl ", "s ")):
            pending.append(line)
        elif line.startswith("f "):
            refs = [r.split("/") for r in line.split()[1:]]
            if not all(args.x_min <= positions[int(r[0]) - 1][0] <= args.x_max for r in refs):
                continue
            body.extend(pending)
            pending = []
            parts = []
            for r in refs:
                v = remap(v_map, r[0])
                t = remap(t_map, r[1]) if len(r) > 1 else ""
                n = remap(n_map, r[2]) if len(r) > 2 else ""
                parts.append("/".join([v, t, n]) if len(r) > 2 else ("/".join([v, t]) if len(r) > 1 else v))
            body.append("f " + " ".join(parts))
            kept += 1

    if kept == 0:
        print("no faces inside the band; nothing written", file=sys.stderr)
        return 1
    output = list(header)
    for old in sorted(v_map, key=v_map.get):
        x, y, z = positions[old - 1]
        output.append("v %.6f %.6f %.6f" % (x + args.shift, y, z))
    output.extend(uvs[old - 1] for old in sorted(t_map, key=t_map.get))
    output.extend(normals[old - 1] for old in sorted(n_map, key=n_map.get))
    output.extend(body)
    with open(args.target, "w", encoding="utf-8") as handle:
        handle.write("\n".join(output) + "\n")
    print(f"kept {kept} faces, {len(v_map)} v, {len(t_map)} vt, {len(n_map)} vn")
    return 0


if __name__ == "__main__":
    sys.exit(main())
