#!/usr/bin/env python3
"""Convert SVG icons to vector drawing data for ui/icons.luau.

Drop a .svg into indeed/tools/icons/ (Lucide/Feather style, stroke or
fill, any viewBox) and run:

    python3 "exodus hub/indeed/tools/svg_to_icons.py"

It regenerates ui/icon_paths.luau: per icon, normalized (0-1)
segments / rings / dots / fill bars that ui/icons.luau draws with
rotated Frames, UICorner and UIStroke at runtime, scaled to the icon
size. No image assets anywhere.

Supported: path (M/L/H/V/C/S/Q/T/A/Z, absolute and relative), rect,
circle, ellipse, line, polyline, polygon, g; stroke/fill (inherited),
stroke-width, viewBox, transform translate/scale/rotate/matrix.
Curves flatten to polylines (adaptive, smooth at 14-18px, target
< ~60 instances per icon). Filled paths approximate by scanline bars;
filled circles/rects stay exact. Limitation: gradients, masks, text
and multi-color art collapse to the single theme icon color.
"""
import math
import pathlib
import re
import sys
import xml.etree.ElementTree as ET

HERE = pathlib.Path(__file__).resolve().parent
ICONS_DIR = HERE / "icons"
OUT = HERE.parent.parent / "ui" / "icon_paths.luau"

# --- affine transforms (a, b, c, d, e, f): x' = a x + c y + e --------


def compose(m, n):
    a, b, c, d, e, f = m
    g, h, i, j, k, l = n
    return (a * g + c * h, b * g + d * h, a * i + c * j, b * i + d * j, a * k + c * l + e, b * k + d * l + f)


def apply(m, x, y):
    a, b, c, d, e, f = m
    return (a * x + c * y + e, b * x + d * y + f)


def parse_transform(text):
    m = (1, 0, 0, 1, 0, 0)
    for name, args in re.findall(r"(\w+)\(([^)]*)\)", text or ""):
        v = [float(t) for t in re.split(r"[\s,]+", args.strip()) if t]
        if name == "translate":
            t = (1, 0, 0, 1, v[0], v[1] if len(v) > 1 else 0)
        elif name == "scale":
            t = (v[0], 0, 0, v[1] if len(v) > 1 else v[0], 0, 0)
        elif name == "rotate":
            r = math.radians(v[0])
            t = (math.cos(r), math.sin(r), -math.sin(r), math.cos(r), 0, 0)
            if len(v) > 2:
                t = compose(compose((1, 0, 0, 1, v[1], v[2]), t), (1, 0, 0, 1, -v[1], -v[2]))
        elif name == "matrix" and len(v) == 6:
            t = tuple(v)
        else:
            continue
        m = compose(m, t)
    return m


# --- path flattening ---------------------------------------------------

TOKEN = re.compile(r"([MLHVCSQTAZmlhvcsqtaz])|(-?\d*\.?\d+(?:e[-+]?\d+)?)")


def flatten_cubic(p0, p1, p2, p3, out, depth=0):
    def dist(p, a, b):
        ax, ay = a
        bx, by = b
        px, py = p
        dx, dy = bx - ax, by - ay
        if dx == dy == 0:
            return math.hypot(px - ax, py - ay)
        return abs(dy * px - dx * py + bx * ay - by * ax) / math.hypot(dx, dy)

    if depth > 6 or max(dist(p1, p0, p3), dist(p2, p0, p3)) < 0.15:
        out.append(p3)
        return
    mid = lambda a, b: ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
    a, b, c = mid(p0, p1), mid(p1, p2), mid(p2, p3)
    d, e = mid(a, b), mid(b, c)
    f = mid(d, e)
    flatten_cubic(p0, a, d, f, out, depth + 1)
    flatten_cubic(f, e, c, p3, out, depth + 1)


def arc_points(p0, rx, ry, rot, large, sweep, p1):
    if rx == 0 or ry == 0 or p0 == p1:
        return [p1]
    rx, ry = abs(rx), abs(ry)
    phi = math.radians(rot % 360)
    cos_p, sin_p = math.cos(phi), math.sin(phi)
    dx, dy = (p0[0] - p1[0]) / 2, (p0[1] - p1[1]) / 2
    x1 = cos_p * dx + sin_p * dy
    y1 = -sin_p * dx + cos_p * dy
    lam = x1 * x1 / rx**2 + y1 * y1 / ry**2
    if lam > 1:
        rx, ry = rx * math.sqrt(lam), ry * math.sqrt(lam)
    num = rx**2 * ry**2 - rx**2 * y1**2 - ry**2 * x1**2
    den = rx**2 * y1**2 + ry**2 * x1**2
    co = math.sqrt(max(0, num / den)) * (1 if large != sweep else -1)
    cx1, cy1 = co * rx * y1 / ry, -co * ry * x1 / rx
    cx = cos_p * cx1 - sin_p * cy1 + (p0[0] + p1[0]) / 2
    cy = sin_p * cx1 + cos_p * cy1 + (p0[1] + p1[1]) / 2

    def angle(ux, uy, vx, vy):
        d = math.hypot(ux, uy) * math.hypot(vx, vy)
        a = math.acos(max(-1, min(1, (ux * vx + uy * vy) / d))) if d else 0
        return -a if ux * vy - uy * vx < 0 else a

    theta = angle(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry)
    delta = angle((x1 - cx1) / rx, (y1 - cy1) / ry, (-x1 - cx1) / rx, (-y1 - cy1) / ry)
    if not sweep and delta > 0:
        delta -= 2 * math.pi
    if sweep and delta < 0:
        delta += 2 * math.pi
    steps = max(4, int(abs(delta) / (math.pi / 12)))
    pts = []
    for i in range(1, steps + 1):
        t = theta + delta * i / steps
        x, y = rx * math.cos(t), ry * math.sin(t)
        pts.append((cos_p * x - sin_p * y + cx, sin_p * x + cos_p * y + cy))
    return pts


def parse_path(d):
    """Return list of subpaths, each a list of points (closed flag last)."""
    tokens = [(m.group(1), m.group(2)) for m in TOKEN.finditer(d.replace(",", " "))]
    subs, pts, cmd, i = [], [], None, 0
    cur = start = (0.0, 0.0)
    prev_cubic = prev_quad = None

    def nums(n):
        nonlocal i
        vals = []
        while len(vals) < n and i < len(tokens) and tokens[i][1] is not None:
            vals.append(float(tokens[i][1]))
            i += 1
        return vals

    def flush(closed=False):
        nonlocal pts
        if len(pts) > 1:
            subs.append((pts, closed))
        pts = []

    while i < len(tokens):
        if tokens[i][0]:
            cmd = tokens[i][0]
            i += 1
            if cmd in "Zz":
                if pts and pts[-1] != start:
                    pts.append(start)
                flush(closed=True)
                cur = start
                prev_cubic = prev_quad = None
                continue
        if cmd is None:
            break
        rel = cmd.islower()
        op = cmd.upper()
        if op == "M":
            flush()
            x, y = nums(2)
            cur = (cur[0] + x, cur[1] + y) if rel else (x, y)
            start, pts = cur, [cur]
            cmd = "l" if rel else "L"
            prev_cubic = prev_quad = None
        elif op == "L":
            x, y = nums(2)
            cur = (cur[0] + x, cur[1] + y) if rel else (x, y)
            pts.append(cur)
            prev_cubic = prev_quad = None
        elif op == "H":
            (x,) = nums(1)
            cur = (cur[0] + x if rel else x, cur[1])
            pts.append(cur)
            prev_cubic = prev_quad = None
        elif op == "V":
            (y,) = nums(1)
            cur = (cur[0], cur[1] + y if rel else y)
            pts.append(cur)
            prev_cubic = prev_quad = None
        elif op in "CS":
            if op == "C":
                v = nums(6)
                p1 = (cur[0] + v[0], cur[1] + v[1]) if rel else (v[0], v[1])
                p2 = (cur[0] + v[2], cur[1] + v[3]) if rel else (v[2], v[3])
                p3 = (cur[0] + v[4], cur[1] + v[5]) if rel else (v[4], v[5])
            else:
                v = nums(4)
                p1 = (2 * cur[0] - prev_cubic[0], 2 * cur[1] - prev_cubic[1]) if prev_cubic else cur
                p2 = (cur[0] + v[0], cur[1] + v[1]) if rel else (v[0], v[1])
                p3 = (cur[0] + v[2], cur[1] + v[3]) if rel else (v[2], v[3])
            flatten_cubic(cur, p1, p2, p3, pts)
            prev_cubic, prev_quad, cur = p2, None, p3
        elif op in "QT":
            if op == "Q":
                v = nums(4)
                q = (cur[0] + v[0], cur[1] + v[1]) if rel else (v[0], v[1])
                p3 = (cur[0] + v[2], cur[1] + v[3]) if rel else (v[2], v[3])
            else:
                v = nums(2)
                q = (2 * cur[0] - prev_quad[0], 2 * cur[1] - prev_quad[1]) if prev_quad else cur
                p3 = (cur[0] + v[0], cur[1] + v[1]) if rel else (v[0], v[1])
            c1 = (cur[0] + 2 / 3 * (q[0] - cur[0]), cur[1] + 2 / 3 * (q[1] - cur[1]))
            c2 = (p3[0] + 2 / 3 * (q[0] - p3[0]), p3[1] + 2 / 3 * (q[1] - p3[1]))
            flatten_cubic(cur, c1, c2, p3, pts)
            prev_quad, prev_cubic, cur = q, None, p3
        elif op == "A":
            v = nums(7)
            p1 = (cur[0] + v[5], cur[1] + v[6]) if rel else (v[5], v[6])
            pts.extend(arc_points(cur, v[0], v[1], v[2], bool(v[3]), bool(v[4]), p1))
            prev_cubic = prev_quad = None
            cur = p1
        else:
            break
    flush()
    return subs


# --- element walk ------------------------------------------------------


def style_of(el, inherited):
    style = dict(inherited)
    for key in ("fill", "stroke", "stroke-width"):
        if el.get(key) is not None:
            style[key] = el.get(key)
    for decl in (el.get("style") or "").split(";"):
        if ":" in decl:
            k, v = decl.split(":", 1)
            if k.strip() in ("fill", "stroke", "stroke-width"):
                style[k.strip()] = v.strip()
    return style


def convert(svg_path):
    root = ET.parse(svg_path).getroot()
    vb = [float(t) for t in re.split(r"[\s,]+", root.get("viewBox", "0 0 24 24").strip())]
    min_x, min_y, w, h = vb
    size = max(w, h)
    base = compose((1 / size, 0, 0, 1 / size, -min_x / size, -min_y / size), (1, 0, 0, 1, (size - w) / 2, (size - h) / 2))
    icon = {"segments": [], "rings": [], "dots": [], "bars": []}

    def norm(m, x, y):
        return apply(compose(base, m), x, y)

    def width_of(style, m):
        scale = math.hypot(m[0], m[1]) / size
        return float(style.get("stroke-width", 2)) * scale

    def add_polyline(pts, closed, style, m):
        pts = [norm(m, x, y) for x, y in pts]
        if style.get("fill", "black") != "none" and closed:
            scanline_fill(pts, icon)
        if style.get("stroke", "none") != "none":
            sw = width_of(style, m)
            for a, b in zip(pts, pts[1:]):
                if math.hypot(b[0] - a[0], b[1] - a[1]) > 0.004:
                    icon["segments"].append((a[0], a[1], b[0], b[1], sw))

    def walk(el, m, style):
        m = compose(m, parse_transform(el.get("transform")))
        style = style_of(el, style)
        tag = el.tag.split("}")[-1]
        f = lambda name, default=0.0: float(el.get(name, default))
        if tag == "path":
            for pts, closed in parse_path(el.get("d", "")):
                add_polyline(pts, closed, style, m)
        elif tag in ("polyline", "polygon"):
            vals = [float(t) for t in re.split(r"[\s,]+", el.get("points", "").strip()) if t]
            pts = list(zip(vals[::2], vals[1::2]))
            if tag == "polygon" and pts:
                pts.append(pts[0])
            add_polyline(pts, tag == "polygon", style, m)
        elif tag == "line":
            add_polyline([(f("x1"), f("y1")), (f("x2"), f("y2"))], False, style, m)
        elif tag in ("circle", "ellipse"):
            cx, cy = f("cx"), f("cy")
            rx = f("r") if tag == "circle" else f("rx")
            ry = f("r") if tag == "circle" else f("ry")
            ncx, ncy = norm(m, cx, cy)
            scale = math.hypot(m[0], m[1]) / size
            if abs(rx - ry) < 0.01 and abs(m[1]) < 0.01:
                if style.get("fill", "black") != "none":
                    icon["dots"].append((ncx, ncy, rx * 2 * scale))
                if style.get("stroke", "none") != "none":
                    icon["rings"].append((ncx, ncy, rx * 2 * scale, width_of(style, m)))
            else:
                pts = [(cx + rx * math.cos(t), cy + ry * math.sin(t)) for t in [i * math.pi / 16 for i in range(33)]]
                add_polyline(pts, True, style, m)
        elif tag == "rect":
            x, y, rw, rh = f("x"), f("y"), f("width"), f("height")
            if style.get("fill", "black") != "none" and abs(m[1]) < 0.01:
                x0, y0 = norm(m, x, y)
                x1, y1 = norm(m, x + rw, y + rh)
                icon["bars"].append((min(x0, x1), min(y0, y1), abs(x1 - x0), abs(y1 - y0)))
            add_polyline([(x, y), (x + rw, y), (x + rw, y + rh), (x, y + rh), (x, y)], True, {**style, "fill": "none"}, m)
        for child in el:
            walk(child, m, style)

    walk(root, (1, 0, 0, 1, 0, 0), {"fill": "black", "stroke": "none", "stroke-width": "2"})
    icon["segments"] = merge_collinear(icon["segments"])
    return icon


def scanline_fill(pts, icon):
    ys = [p[1] for p in pts]
    y0, y1 = min(ys), max(ys)
    step = max(0.028, (y1 - y0) / 26)
    y = y0 + step / 2
    while y < y1:
        xs = []
        for (ax, ay), (bx, by) in zip(pts, pts[1:] + pts[:1]):
            if (ay <= y < by) or (by <= y < ay):
                xs.append(ax + (y - ay) / (by - ay) * (bx - ax))
        xs.sort()
        for a, b in zip(xs[::2], xs[1::2]):
            if b - a > 0.004:
                icon["bars"].append((a, y - step / 2, b - a, step * 1.15))
        y += step


def merge_collinear(segments):
    merged = []
    for seg in segments:
        if merged:
            px1, py1, px2, py2, pw = merged[-1]
            x1, y1, x2, y2, w = seg
            if abs(pw - w) < 1e-6 and abs(px2 - x1) < 1e-6 and abs(py2 - y1) < 1e-6:
                cross = (px2 - px1) * (y2 - y1) - (py2 - py1) * (x2 - x1)
                dot = (px2 - px1) * (x2 - x1) + (py2 - py1) * (y2 - y1)
                if abs(cross) < 1e-6 and dot > 0:
                    merged[-1] = (px1, py1, x2, y2, pw)
                    continue
        merged.append(seg)
    return merged


def fmt(values):
    return "{ " + ", ".join(f"{v:.4f}".rstrip("0").rstrip(".") for v in values) + " }"


def main():
    icons = {}
    for svg in sorted(ICONS_DIR.glob("*.svg")):
        icons[svg.stem] = convert(svg)
    lines = [
        "-- [[ ui/icon_paths: GENERATED by indeed/tools/svg_to_icons.py from",
        "-- indeed/tools/icons/*.svg -- do not edit by hand. Drop a .svg there",
        "-- and re-run the converter. Data is normalized 0-1: segments",
        "-- {x1,y1,x2,y2,width}, rings {x,y,diameter,width}, dots",
        "-- {x,y,diameter}, bars {x,y,width,height} (scanline fill). ]]",
        "--!optimize 2",
        "",
        "return {",
    ]
    for name, icon in icons.items():
        count = sum(len(icon[k]) for k in icon)
        lines.append(f"  {name} = {{ -- {count} instances")
        for key in ("segments", "rings", "dots", "bars"):
            if icon[key]:
                lines.append(f"    {key} = {{")
                lines += [f"      {fmt(item)}," for item in icon[key]]
                lines.append("    },")
        lines.append("  },")
        print(f"{name}: {count} instances ({len(icon['segments'])} segments, {len(icon['rings'])} rings, {len(icon['dots'])} dots, {len(icon['bars'])} bars)")
    lines.append("}")
    OUT.write_text("\n".join(lines) + "\n")
    print(f"wrote {OUT} ({len(icons)} icons)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
