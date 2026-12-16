import sys, numpy as np, cv2
sys.path.insert(0, '.'); sys.path.insert(0, '/Users/ianlove/.claude/mockup-tools')
from detect import find_screen, quad_by_scan
from fitquad import fit_quad
from screenfit import model_screen
SHOTS = '/Users/ianlove/workspaces/scorecaddie-app/design/screenshots/mock/'
OUT = '/Users/ianlove/workspaces/scorecaddie-app/design/mockups/'
SW, SH = 1206, 2622          # iPhone 17 capture, 3x
CORNER = 165                 # 55pt display corner radius
ISLAND = (415, 42, 789, 151) # Dynamic Island in capture px

def scan_quad(img, center, thr, rows, cols, body_aspect=71.5/149.6, inner=None):
    """Edge points only on stretches of the frame the hand does not cover."""
    g = cv2.GaussianBlur(cv2.cvtColor(img, cv2.COLOR_BGR2GRAY), (5, 5), 0).astype(np.float32)
    H, W = g.shape; cx, cy = int(center[0] * W), int(center[1] * H)
    def first(line, i, step):
        while 0 <= i < len(line):
            if line[i] > thr: return i
            i += step
    P = {k: [] for k in 'LRTB'}
    for k, ranges in rows.items():
        for a, b in ranges:
            for y in range(int(a * H), int(b * H), 3):
                v = first(g[y], cx, -1 if k == 'L' else 1)
                if v is not None: P[k].append((v, y))
    for k, ranges in cols.items():
        for a, b in ranges:
            for x in range(int(a * W), int(b * W), 3):
                v = first(g[:, x], cy, -1 if k == 'T' else 1)
                if v is not None: P[k].append((x, v))
    L = {}
    for k, p in P.items():
        if not p: continue
        p = np.float32(p); v = p[:, 1] if k in 'TB' else p[:, 0]
        med = np.median(v); keep = np.abs(v - med) < max(10, 3 * np.median(np.abs(v - med)) + 1)
        L[k] = cv2.fitLine(p[keep], cv2.DIST_HUBER, 0, .01, .01).flatten()
    def X(a, b):
        vx1, vy1, x1, y1 = a; vx2, vy2, x2, y2 = b
        t = np.linalg.solve([[vx1, -vx2], [vy1, -vy2]], [x2 - x1, y2 - y1]); return [x1 + vx1 * t[0], y1 + vy1 * t[0]]
    if 'B' not in L:   # bottom hidden by the palm: parallel to the top, at the body's real height
        tl, tr = np.float32(X(L['T'], L['L'])), np.float32(X(L['T'], L['R']))
        w = np.linalg.norm(tr - tl); vx, vy, x0, y0 = L['T']
        nx, ny = -vy, vx
        if ny < 0: nx, ny = -nx, -ny
        h = w / (body_aspect if inner is None else inner)
        L['B'] = np.float32([vx, vy, x0 + nx * h, y0 + ny * h])
    return np.float32([X(L['T'], L['L']), X(L['T'], L['R']), X(L['B'], L['R']), X(L['B'], L['L'])])

def inset(q, ix, iy):
    M = cv2.getPerspectiveTransform(np.float32([[0, 0], [1, 0], [1, 1], [0, 1]]), q)
    return cv2.perspectiveTransform(np.float32([[[ix, iy], [1 - ix, iy], [1 - ix, 1 - iy], [ix, 1 - iy]]]), M)[0]

def screen_shape():
    m = np.zeros((SH, SW), np.uint8)
    cv2.rectangle(m, (CORNER, 0), (SW - CORNER, SH), 255, -1); cv2.rectangle(m, (0, CORNER), (SW, SH - CORNER), 255, -1)
    for cx, cy in [(CORNER, CORNER), (SW - CORNER, CORNER), (CORNER, SH - CORNER), (SW - CORNER, SH - CORNER)]:
        cv2.circle(m, (cx, cy), CORNER, 255, -1, cv2.LINE_AA)
    return m

def add_island(shot):
    x0, y0, x1, y1 = ISLAND; r = (y1 - y0) // 2
    big = np.zeros((SH * 4, SW * 4), np.uint8)   # supersampled pill for clean edges
    cv2.rectangle(big, ((x0 + r) * 4, y0 * 4), ((x1 - r) * 4, y1 * 4), 255, -1)
    cv2.circle(big, ((x0 + r) * 4, (y0 + r) * 4), r * 4, 255, -1); cv2.circle(big, ((x1 - r) * 4, (y0 + r) * 4), r * 4, 255, -1)
    a = cv2.resize(big, (SW, SH), interpolation=cv2.INTER_AREA).astype(np.float32)[..., None] / 255
    return shot * (1 - a) + np.float32([4, 4, 5]) * a

def skin(img):
    hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV)
    s = ((hsv[..., 0] < 25) | (hsv[..., 0] > 165)) & (hsv[..., 1] > 55) & (hsv[..., 2] > 35)
    s = cv2.morphologyEx(s.astype(np.uint8), cv2.MORPH_OPEN, np.ones((5, 5), np.uint8))
    return cv2.morphologyEx(s, cv2.MORPH_CLOSE, np.ones((9, 9), np.uint8))

def render(scene, shot_name, quad, ix, iy, light, refl, out, hands=False, grain=2.0, soften=0.7, glare=0.06):
    img = cv2.imread(scene); H, W = img.shape[:2]
    q = inset(quad, ix, iy)
    shot = add_island(cv2.imread(SHOTS + shot_name + '.png').astype(np.float32))
    M = cv2.getPerspectiveTransform(np.float32([[0, 0], [SW, 0], [SW, SH], [0, SH]]), q)
    mask = cv2.warpPerspective(screen_shape(), M, (W, H), flags=cv2.INTER_AREA).astype(np.float32) / 255
    mask = cv2.erode(mask, np.ones((3, 3), np.uint8))          # tuck ~1-2px under the bezel
    occl = np.zeros((H, W), np.float32)
    if hands:
        s = skin(img); n, lab, st, _ = cv2.connectedComponentsWithStats(s, 8)
        inside = mask > 0.5
        for i in range(1, n):
            comp = lab == i
            # a real finger reaches in from outside the glass; a reflected hand lives only inside it
            if (comp & inside).sum() > 50 and (comp & ~inside).sum() > 0.3 * comp.sum(): occl[comp & (mask > 0.02)] = 1
        occl = cv2.GaussianBlur(cv2.dilate(occl, np.ones((3, 3), np.uint8)), (0, 0), 1.2)
    light_ui = shot_name.endswith('-light')
    # Light UI: keep the photo's bright reflections but not its dark blotches (they are reflections of
    # the room in black glass, which a lit white screen would wash out).
    rgb, alpha = model_screen((H, W), shot, q, mask, original_screen_bgr=img.astype(np.float32),
                              light=light, refl_gain=refl * (0.45 if light_ui else 1), grain=grain, soften=soften,
                              glare=glare, shade_range=(0.97, 1.03) if light_ui else (0.85, 1.15))
    alpha = alpha * (1 - occl)
    res = img.astype(np.float32) * (1 - alpha[..., None]) + rgb * alpha[..., None]
    cv2.imwrite(OUT + out + '.jpg', np.clip(res, 0, 255).astype(np.uint8), [cv2.IMWRITE_JPEG_QUALITY, 92])
    return q

S = 'scenes/'
BLACK = (0.019, 0.009)   # black front (display + bezel) -> display
OUTER = (0.034, 0.016)   # outer body edge -> display
def black_quad(f, seed=None): return fit_quad(find_screen(cv2.imread(f), seed=seed))

jobs = [
  (S+'dayA1.png', 'player-home-light', lambda f: black_quad(f), BLACK, (-0.8, -0.5), 0.6, 'player-home-light', False),
  (S+'dayA2.png', 'coach-home-light',  lambda f: black_quad(f), BLACK, (-0.8, -0.5), 0.6, 'coach-home-light', False),
  (S+'nightC1.png', 'player-home-dark', lambda f: black_quad(f), BLACK, (-0.9, -0.3), 0.5, 'player-home-dark', False),
  (S+'nightC2.png', 'coach-home-dark',  lambda f: black_quad(f), BLACK, (-0.9, -0.3), 0.5, 'coach-home-dark', False),
  (S+'dayB1.jpg', 'player-you-light', lambda f: scan_quad(cv2.imread(f), (.5, .5), 105,
        {'L': [(.25, .37), (.62, .75)], 'R': [(.25, .45)]}, {'T': [(.4, .6)], 'B': [(.4, .6)]}), OUTER, (-0.7, -0.6), 0.6, 'player-you-light', True),
  (S+'dayB2.jpg', 'coach-you-light', lambda f: scan_quad(cv2.imread(f), (.5, .5), 105,
        {'L': [(.22, .37), (.66, .78)], 'R': [(.21, .38)]}, {'T': [(.4, .6)]}), OUTER, (0.6, -0.7), 0.6, 'coach-you-light', True),
  (S+'nightE1.jpg', 'player-you-dark', lambda f: scan_quad(cv2.imread(f), (.5, .5), 70, inner=69.2/147.4, rows=
        {'L': [(.3, .4), (.62, .72)], 'R': [(.28, .45)]}, cols={'T': [(.42, .58)]}), BLACK, (0.2, -0.9), 0.5, 'player-you-dark', True),
  (S+'nightE2.jpg', 'coach-you-dark', lambda f: scan_quad(cv2.imread(f), (.5, .5), 70, inner=69.2/147.4, rows=
        {'L': [(.22, .33), (.62, .74)], 'R': [(.22, .36)]}, cols={'T': [(.42, .6)]}), BLACK, (0.3, -0.9), 0.5, 'coach-you-dark', True),
]
only = sys.argv[1:]
for f, shot, qf, (ix, iy), light, refl, out, hands in jobs:
    if only and out not in only: continue
    quad = qf(f); q = render(f, shot, quad, ix, iy, light, refl, out, hands)
    sw = np.linalg.norm(q[1] - q[0]); sh = np.linalg.norm(q[3] - q[0])
    print(out, 'aspect %.3f (capture %.3f)' % (sw / sh, SW / SH), q.round(0).tolist())
