#!/usr/bin/env python3
"""Tiny SVG path sampler for the flat KartDirectory track-map SVGs (M/m L/l H/h V/v C/c S/s Z). Returns lists of (x,y) per <path>/<line> with its class.
  python tools/svg_polyline.py map.svg out.png   # renders cls-1 (blue, the layout) black and cls-2 (grey) grey
"""
import re, sys, numpy as np

def bez(p0, p1, p2, p3, n=30):
    t = np.linspace(0, 1, n)[:, None]
    return ((1-t)**3)*p0 + 3*((1-t)**2)*t*p1 + 3*(1-t)*t*t*p2 + (t**3)*p3

def parse_d(d):
    toks = re.findall(r'[A-Za-z]|-?\d*\.?\d+(?:e-?\d+)?', d)
    i = 0; cmd = None; cur = np.zeros(2); start = cur.copy(); last_c2 = None; paths = []; pts = []
    def num():
        nonlocal i; v = float(toks[i]); i += 1; return v
    while i < len(toks):
        if re.match(r'[A-Za-z]', toks[i]): cmd = toks[i]; i += 1
        rel = cmd.islower(); c = cmd.upper()
        if c == 'M':
            p = np.array([num(), num()]); cur = cur + p if rel else p; start = cur.copy()
            if pts: paths.append(pts)
            pts = [cur.copy()]; cmd = 'l' if rel else 'L'; last_c2 = None
        elif c == 'L':
            p = np.array([num(), num()]); cur = cur + p if rel else p; pts.append(cur.copy()); last_c2 = None
        elif c == 'H':
            x = num(); cur = np.array([cur[0] + x if rel else x, cur[1]]); pts.append(cur.copy()); last_c2 = None
        elif c == 'V':
            y = num(); cur = np.array([cur[0], cur[1] + y if rel else y]); pts.append(cur.copy()); last_c2 = None
        elif c in 'CS':
            if c == 'C':
                p1 = np.array([num(), num()]); p1 = cur + p1 if rel else p1
            else:
                p1 = 2*cur - last_c2 if last_c2 is not None else cur.copy()
            p2 = np.array([num(), num()]); p2 = cur + p2 if rel else p2
            p3 = np.array([num(), num()]); p3 = cur + p3 if rel else p3
            seg = bez(cur, p1, p2, p3); pts += list(seg[1:]); cur = p3; last_c2 = p2
        elif c == 'Z':
            pts.append(start.copy()); cur = start.copy(); last_c2 = None
        else: raise ValueError(cmd)
    if pts: paths.append(pts)
    return [np.array(p) for p in paths]

def load(svg):
    t = open(svg, encoding='utf8').read(); out = []
    for m in re.finditer(r'<(path|line)\b([^>]*)/>', t):
        a = m.group(2); cls = re.search(r'class="([^"]+)"', a); cls = cls.group(1) if cls else ''
        if m.group(1) == 'path':
            for p in parse_d(re.search(r' d="([^"]+)"', a).group(1)): out.append((cls, p))
        else:
            g = lambda k: float(re.search(k + r'="([^"]+)"', a).group(1))
            out.append((cls, np.array([[g('x1'), g('y1')], [g('x2'), g('y2')]])))
    vb = re.search(r'viewBox="([^"]+)"', t).group(1).split(); return out, [float(v) for v in vb]

if __name__ == '__main__':
    from PIL import Image, ImageDraw
    items, vb = load(sys.argv[1]); W, H = int(vb[2]), int(vb[3])
    im = Image.new('RGB', (W, H), 'white'); dr = ImageDraw.Draw(im)
    for cls, p in items:
        col = (0, 0, 0) if 'cls-1' in cls else (150, 150, 150)
        dr.line([tuple(q) for q in p], fill=col, width=12 if 'cls-1' in cls else 8)
    im.save(sys.argv[2]); print(len(items), 'polylines', im.size)
