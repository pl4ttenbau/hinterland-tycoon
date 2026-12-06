#!/usr/bin/env python3
"""Subdivide the long faces of an extruded OBJ tile along local Z.

PathMesh3D bends a tile along its Path3D only by moving the tile's existing vertices. A rail that is a
single box from z = -6 to z = +6 therefore stays a straight 12 m chord on a curve. This script cuts
every face that spans the tile's full Z range into `--segments` equal slices, interpolating positions
and UVs linearly, so the tile can follow a bend. Faces that lie in one Z plane (end caps) and the
rest of the file (objects, materials, smoothing groups) are kept as they are.

Only quads whose corners sit at the tile's two Z extremes are cut; that is what an extruded profile
produces. Anything else is copied unchanged.

Usage: subdivide_obj_along_z.py IN.obj OUT.obj [--segments 24]
"""
import argparse
import sys


def parse_ref(ref: str) -> tuple[int, int | None, int | None]:
    parts = ref.split("/")
    vi = int(parts[0])
    ti = int(parts[1]) if len(parts) > 1 and parts[1] else None
    ni = int(parts[2]) if len(parts) > 2 and parts[2] else None
    return vi, ti, ni


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("source")
    parser.add_argument("target")
    parser.add_argument("--segments", type=int, default=24)
    args = parser.parse_args()

    with open(args.source, encoding="utf-8") as handle:
        lines = handle.read().splitlines()

    positions = [[float(x) for x in line.split()[1:4]] for line in lines if line.startswith("v ")]
    uvs = [[float(x) for x in line.split()[1:3]] for line in lines if line.startswith("vt ")]
    z_min = min(p[2] for p in positions)
    z_max = max(p[2] for p in positions)

    # New vertices and UVs are appended after all existing ones, so original indices stay valid.
    new_positions: list[list[float]] = []
    new_uvs: list[list[float]] = []
    out_faces: dict[int, list[str]] = {}

    def add_position(p: list[float]) -> int:
        new_positions.append(p)
        return len(positions) + len(new_positions)

    def add_uv(t: list[float]) -> int:
        new_uvs.append(t)
        return len(uvs) + len(new_uvs)

    def lerp(a: list[float], b: list[float], f: float) -> list[float]:
        return [x + (y - x) * f for x, y in zip(a, b)]

    cut = 0
    for line_no, line in enumerate(lines):
        if not line.startswith("f "):
            continue
        refs = [parse_ref(r) for r in line.split()[1:]]
        if len(refs) != 4:
            continue
        zs = [positions[vi - 1][2] for vi, _, _ in refs]
        near_max = [abs(z - z_max) < 1e-6 for z in zs]
        near_min = [abs(z - z_min) < 1e-6 for z in zs]
        if not all(a or b for a, b in zip(near_max, near_min)) or sum(near_max) != 2:
            continue
        # Walk the quad as two edges running along Z: (a0 -> a1) and (b0 -> b1), with *0 at z_max.
        # Quad corners are in winding order; find the corner pairs that share the same Z extreme.
        for start in range(4):
            c0, c1, c2, c3 = (refs[(start + k) % 4] for k in range(4))
            m = [near_max[(start + k) % 4] for k in range(4)]
            if m[0] and m[1] and not m[2] and not m[3]:
                break
        else:
            continue
        # c0,c1 at z_max; c2 follows c1 along the side, c3 follows c0. Edges along Z: c1->c2 and c0->c3.
        segments = args.segments
        rows: list[tuple[list[int], list[int | None]]] = []
        normal = c0[2]
        for step in range(segments + 1):
            f = step / segments
            row_v: list[int] = []
            row_t: list[int | None] = []
            for top, bottom in ((c0, c3), (c1, c2)):
                if step == 0:
                    row_v.append(top[0]); row_t.append(top[1])
                elif step == segments:
                    row_v.append(bottom[0]); row_t.append(bottom[1])
                else:
                    row_v.append(add_position(lerp(positions[top[0] - 1], positions[bottom[0] - 1], f)))
                    if top[1] is not None and bottom[1] is not None:
                        row_t.append(add_uv(lerp(uvs[top[1] - 1], uvs[bottom[1] - 1], f)))
                    else:
                        row_t.append(None)
            rows.append((row_v, row_t))

        def ref(v: int, t: int | None) -> str:
            t_part = str(t) if t is not None else ""
            n_part = str(normal) if normal is not None else ""
            return f"{v}/{t_part}/{n_part}" if n_part else (f"{v}/{t_part}" if t_part else str(v))

        faces = []
        for step in range(segments):
            (v_a, t_a), (v_b, t_b) = rows[step], rows[step + 1]
            # Same winding as the source quad: c0, c1, c2, c3.
            faces.append("f " + " ".join([ref(v_a[0], t_a[0]), ref(v_a[1], t_a[1]),
                                           ref(v_b[1], t_b[1]), ref(v_b[0], t_b[0])]))
        out_faces[line_no] = faces
        cut += 1

    if cut == 0:
        print("no faces spanning the full Z range found; nothing written", file=sys.stderr)
        return 1

    # Importers such as Godot's read the file top to bottom and reject a face that references data
    # not read yet. So all vertex data (original order first, keeping indices valid, then the new
    # entries) goes before the first face; objects, materials and faces follow in their old order.
    data_prefixes = ("v ", "vt ", "vn ")
    # The header (comments, mtllib) is everything before the first data, object or face line.
    body_start = next(i for i, l in enumerate(lines) if l.startswith(data_prefixes + ("o ", "g ", "f ")))
    output: list[str] = lines[:body_start]
    output.extend(l for l in lines if l.startswith("v "))
    output.extend("v %.6f %.6f %.6f" % tuple(p) for p in new_positions)
    output.extend(l for l in lines if l.startswith("vt "))
    output.extend("vt %.6f %.6f" % tuple(t) for t in new_uvs)
    output.extend(l for l in lines if l.startswith("vn "))
    for line_no in range(body_start, len(lines)):
        if not lines[line_no].startswith(data_prefixes):
            output.extend(out_faces.get(line_no, [lines[line_no]]))
    with open(args.target, "w", encoding="utf-8") as handle:
        handle.write("\n".join(output) + "\n")
    print(f"cut {cut} faces into {args.segments} slices: +{len(new_positions)} v, +{len(new_uvs)} vt")
    return 0


if __name__ == "__main__":
    sys.exit(main())
