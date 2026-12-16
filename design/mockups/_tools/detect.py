import sys, numpy as np, cv2
sys.path.insert(0, '/Users/ianlove/.claude/mockup-tools')
from fitquad import fit_quad
def find_screen(img, thr=34, lo=10, seed=None):
    g = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
    H, W = g.shape
    n, lab, st, cen = cv2.connectedComponentsWithStats((g < thr).astype(np.uint8), 8)
    best = None
    if seed is not None:
        seed = (int(seed[0] * W), int(seed[1] * H)); n = 0
    for i in range(1, n):
        x, y, w, h, a = st[i]
        if a < H * W * 0.01 or w == W or h == H: continue
        fill = a / (w * h); asp = w / h
        if fill > 0.8 and 0.3 < asp < 0.7:
            if best is None or a > best[1]: best = (i, a)
    if seed is None: seed = tuple(int(v) for v in cen[best[0]])
    m = np.zeros((H + 2, W + 2), np.uint8)
    cv2.floodFill(img.copy(), m, seed, 0, (lo,) * 3, (lo,) * 3, cv2.FLOODFILL_FIXED_RANGE | cv2.FLOODFILL_MASK_ONLY | (255 << 8))
    mask = m[1:-1, 1:-1] > 0
    mask = cv2.morphologyEx(mask.astype(np.uint8), cv2.MORPH_CLOSE, np.ones((9, 9), np.uint8)) > 0
    # fill holes (reflections) inside the screen
    cnt, _ = cv2.findContours(mask.astype(np.uint8), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    c = max(cnt, key=cv2.contourArea); full = np.zeros_like(mask, np.uint8); cv2.drawContours(full, [c], -1, 1, -1)
    return full > 0
if __name__ == '__main__':
    for f in sys.argv[1:]:
        img = cv2.imread(f); m = find_screen(img); q = fit_quad(m)
        cov = np.zeros(m.shape, np.uint8); cv2.fillConvexPoly(cov, q.round().astype(np.int32), 1)
        sw = np.linalg.norm(q[1] - q[0]); sh = np.linalg.norm(q[3] - q[0])
        print(f.split('/')[-1], img.shape[:2], q.round(1).tolist(), 'aspect %.3f' % (sw / sh), 'uncovered', int((m & (cov == 0)).sum()))
        ov = img.copy(); ov[m] = (0.5 * ov[m] + [0, 120, 0]).astype(np.uint8)
        cv2.polylines(ov, [q.round().astype(np.int32)], True, (0, 0, 255), 3)
        cv2.imwrite(f.rsplit('.', 1)[0] + '_det.jpg', cv2.resize(ov, None, fx=0.35, fy=0.35))

def find_screen_hull(img, seed, lum_max=120, sat_max=70):
    """Screen with reflections: neutral-dark pixels connected to the seed, then the convex hull."""
    H, W = img.shape[:2]
    hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV)
    cand = ((hsv[..., 2] < lum_max) & (hsv[..., 1] < sat_max)).astype(np.uint8)
    cand = cv2.morphologyEx(cand, cv2.MORPH_OPEN, np.ones((5, 5), np.uint8))
    n, lab = cv2.connectedComponents(cand, 8)
    sx, sy = int(seed[0] * W), int(seed[1] * H)
    m = (lab == lab[sy, sx]).astype(np.uint8)
    cnt, _ = cv2.findContours(m, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    hull = cv2.convexHull(max(cnt, key=cv2.contourArea))
    full = np.zeros((H, W), np.uint8); cv2.drawContours(full, [hull], -1, 1, -1)
    return full > 0

def quad_by_scan(img, center, thr=105, span=0.22):
    """Inner edge of a bright phone frame around a dark screen: scan out from the centre, fit robust lines."""
    g = cv2.GaussianBlur(cv2.cvtColor(img, cv2.COLOR_BGR2GRAY), (5, 5), 0).astype(np.float32)
    H, W = g.shape; cx, cy = int(center[0] * W), int(center[1] * H)
    def first(line, start, step):
        i = start
        while 0 <= i < len(line):
            if line[i] > thr: return i
            i += step
        return None
    pts = {'L': [], 'R': [], 'T': [], 'B': []}
    for y in range(int(cy - span * H), int(cy + span * H), 4):
        l = first(g[y], cx, -1); r = first(g[y], cx, 1)
        if l is not None: pts['L'].append((l, y))
        if r is not None: pts['R'].append((r, y))
    for x in range(int(cx - span * W * 0.45), int(cx + span * W * 0.45), 4):
        t = first(g[:, x], cy, -1); b = first(g[:, x], cy, 1)
        if t is not None: pts['T'].append((x, t))
        if b is not None: pts['B'].append((x, b))
    lines = {}
    for k, p in pts.items():
        p = np.float32(p)
        # robust: drop points far from the median offset, then Huber fit
        horiz = k in 'TB'; v = p[:, 1] if horiz else p[:, 0]
        med = np.median(v); keep = np.abs(v - med) < max(12, 3 * np.median(np.abs(v - med)))
        lines[k] = cv2.fitLine(p[keep], cv2.DIST_HUBER, 0, .01, .01).flatten()
    def X(a, b):
        vx1, vy1, x1, y1 = a; vx2, vy2, x2, y2 = b
        t = np.linalg.solve([[vx1, -vx2], [vy1, -vy2]], [x2 - x1, y2 - y1]); return [x1 + vx1 * t[0], y1 + vy1 * t[0]]
    return np.float32([X(lines['T'], lines['L']), X(lines['T'], lines['R']), X(lines['B'], lines['R']), X(lines['B'], lines['L'])]), pts
