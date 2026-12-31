# Draws the app icon (2026-12-31, the user's pick): a bevelled glass prism at the companion's tilt on
# black, grainy paper. White light goes in at the left and leaves split; its path is Snell's law, spread
# wider than real glass spreads it so it shows. 64 px and under get thicker glass and light, and no grain.
# Run (needs numpy and pillow): python3 design/AppIcon/prism.py ClickBait/Assets.xcassets/AppIcon.appiconset
import sys
import numpy as np
from PIL import Image


def draw(N, small):
    SS = max(1, 1536 // N) if small else 1
    n = N * SS; px = 824 / n
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32); X = 100 + (xx + .5) * px; Y = 100 + (yy + .5) * px
    rad = np.radians; unit = lambda a: np.array([np.cos(rad(a)), np.sin(rad(a))])
    ss = lambda a, b, v: (lambda t: t * t * (3 - 2 * t))(np.clip((v - a) / (b - a), 0, 1))
    def blur(im, s):
        r = max(1, int(3 * s)); k = np.exp(-.5 * (np.arange(-r, r + 1) / s) ** 2); k /= k.sum()
        f = lambda a, ax: np.apply_along_axis(lambda m: np.convolve(np.pad(m, r, 'edge'), k, 'valid'), ax, a)
        return f(f(im, 0), 1)
    # the glass: an equilateral triangle, its tip 35 degrees left of up
    O = np.array([470., 560.]); R = 300 if not small else 318
    A, B, C = [O + unit(a - 125) * R for a in (0, 120, 240)]
    def side(p, q):
        e = (q - p) / np.hypot(*(q - p)); m = np.array([e[1], -e[0]])
        if np.dot(m, O - p) > 0: m = -m
        return m, (X - p[0]) * m[0] + (Y - p[1]) * m[1], ((X - p[0]) * e[0] + (Y - p[1]) * e[1]) / np.hypot(*(q - p))
    sides = [side(A, B), side(B, C), side(C, A)]          # outward normal, distance (negative inside), place along it
    D = np.stack([s[1] for s in sides]); face = D.argmax(0); inner = D.max(0)
    r = 20.                                                # rounded corners
    near = np.full_like(X, 1e9)
    P = [p + (O - p) / R * 2 * r for p in (A, B, C)]
    def seg(p, s): v = s - p; t = np.clip(((X - p[0]) * v[0] + (Y - p[1]) * v[1]) / (v @ v), 0, 1); return np.hypot(X - p[0] - t * v[0], Y - p[1] - t * v[1])
    for a, b in ((0, 1), (1, 2), (2, 0)): near = np.minimum(near, seg(P[a], P[b]))
    sd = np.where(inner < -r, inner, near - r)             # signed distance to the rounded triangle
    glass = np.clip(.5 - sd / px, 0, 1)
    # the light: white in, split at the first face, out through the second
    def bend(d, m, k): c = d @ m; return k * d + (np.sqrt(1 - k * k * (1 - c * c)) - k * c) * m
    def meet(p, d, a, b): e = b - a; return p + d * (((a[0] - p[0]) * e[1] - (a[1] - p[1]) * e[0]) / (d[0] * e[1] - d[1] * e[0]))
    IN = unit(-57); ENTRY = A + (C - A) * .52
    stops = np.array([[1, .02, .01], [1, .13, .0], [1, .42, .0], [.80, .62, .0], [.03, .95, .05], [.0, .55, .38], [.03, .2, .95], [.22, .05, .8]])
    M = 72; T = np.linspace(0, 1, M); hue = np.stack([np.interp(T * 7, range(8), stops[:, c]) for c in range(3)], 1); hue /= hue.sum(0) / M
    w = 6.5 if not small else 15
    beam = lambda p, d, w: (lambda u, v: np.exp(-.5 * (v / w) ** 2))(None, (X - p[0]) * -d[1] + (Y - p[1]) * d[0])
    along = lambda p, d: (X - p[0]) * d[0] + (Y - p[1]) * d[1]
    fan = np.zeros((n, n, 3), np.float32); core = np.zeros_like(fan); exits = []
    for t, h in zip(T, hue):
        k = 1.38 + .32 * t; d = bend(IN, unit(-5) * 1., 1 / k); x = meet(ENTRY, d, A, B); e = bend(d, unit(-65), k); exits.append(x)
        a = along(x, e); fan += (beam(x, e, w * .95) * ss(-14, 6, a) * (1 + np.clip(a, 0, None) / 48))[..., None] * h / M
        a = along(ENTRY, d); core += (beam(ENTRY, d, w * .62) * ss(-4, 10, a))[..., None] * h / M
    exit = np.mean(exits, 0)
    a = along(ENTRY, IN); white = beam(ENTRY, IN, w * .8) * (1 - ss(-6, 8, a)); haze = beam(ENTRY, IN, 62) * (1 - ss(-40, 60, a))
    dist = np.maximum(sd, 0)
    # light falling on the paper
    L = fan * 1.05 + white[..., None] * 2.6 + haze[..., None] * np.array([.030, .043, .043])
    spot = lambda p, s: np.exp(-.5 * (((X - p[0]) ** 2 + (Y - p[1]) ** 2) / s ** 2))
    L += (np.exp(-dist / 26) * (.006 + .040 * spot(ENTRY, 110) + .022 * spot(C, 110)))[..., None] * np.array([.75, .95, 1.])
    L += (np.exp(-dist / 34) * spot(exit, 100) * .03)[..., None] * np.array([1, .72, .45])
    L += .0030 + .0036 * spot((430, 440), 330)[..., None] * np.array([.9, 1.05, 1.1])
    # the paper's own surface
    g = np.random.default_rng(7); H = sum(k * (lambda b: b / b.std())(blur(g.standard_normal((n, n)).astype(np.float32), s / px)) for s, k in ((1.0, .75), (1.9, .75), (5, .22)))
    gy, gx = np.gradient(H); G = gx * .7 + gy * .72; G = np.clip(1 + (0 if small else .34) * G / G.std(), .25, 2.4)[..., None]
    paper = L * G
    # through the glass, the paper is seen shifted; more so in the bevels
    bevel = 30. if not small else 40.
    m = np.stack([s[0] for s in sides]); nx, ny = m[face][..., 0], m[face][..., 1]
    s = np.clip(-sd / bevel, 0, 1); onbevel = 1 - ss(.94, 1.0, s)
    shift = (10 + 44 * onbevel) / px
    sx = np.clip(xx - nx * shift, 0, n - 1).astype(int); sy = np.clip(yy - ny * shift, 0, n - 1).astype(int)
    seen = np.stack([blur(paper[..., c], 2.2 / px) for c in range(3)], -1)[sy, sx]
    body = seen * np.array([.42, .52, .56]) + .0012
    depth = np.clip(((X - C[0]) * .55 - (Y - C[1]) * .83) / 430, 0, 1)
    body += (np.exp(-depth * 7.5) * .20 + .0025)[..., None] * np.array([.66, .90, 1.0])        # light pooled in the corner nearest the beam
    body += (.016 * np.exp(-.5 * (((X - 470) * .57 + (Y - 540) * .82) / 34) ** 2) * ss(0, .5, depth))[..., None] * np.array([.7, .9, 1.])  # a soft window reflected across the face
    body += core * 1.5 * (.55 + .45 * G)
    # bevels: three polished faces, each catching its own light
    t1, t2, t3 = [np.clip(z[2], 0, 1) for z in sides]; pe = np.clip(((exit - A) @ (B - A)) / ((B - A) @ (B - A)), 0, 1)
    cool = np.array([.80, .95, 1.0]); bell = lambda v, c, s: np.exp(-.5 * ((v - c) / s) ** 2)
    sheen = [(.010 + .16 * bell(t1, .13, .10) + .07 * bell(t1, .88, .07))[..., None] * cool,
             (.012 + .42 * bell(t2, .95, .15) + .055 * bell(t2, .34, .09))[..., None] * cool,
             (.014 + .50 * bell(t3, .46, .09) + .30 * bell(t3, .03, .10) + .06 * bell(t3, .88, .05))[..., None] * cool]
    prof = .22 + .95 * (1 - s) ** 2.2 + .35 * bell(s, .80, .07)
    edge = sum(np.where((face == i)[..., None], sheen[i], 0) for i in range(3)) * prof[..., None]
    ghost = np.zeros_like(edge)                             # the spectrum again, thrown along the bevels
    for i, (tt, c0, c1) in enumerate(((t1, pe - .10, pe + .15), (t2, .12, .42), (t3, .20, .40))):
        v = (tt - c0) / (c1 - c0); col = np.stack([np.interp(v * 7, range(8), stops[:, c]) for c in range(3)], -1)
        ghost += np.where((face == i)[..., None], col * (ss(0, .15, v) * (1 - ss(.85, 1, v)))[..., None], 0) * (.55, .075, .05)[i]
    edge += ghost * (.3 + .7 * s)[..., None]
    body = body * (1 - .45 * onbevel[..., None]) + edge * onbevel[..., None]
    lw = 1.9 if not small else 7.
    rim = np.exp(-.5 * ((sd + lw * 1.3) / lw) ** 2); ridge = np.exp(-.5 * ((sd + bevel) / (lw * .62)) ** 2)
    glint = sum(np.where((face == i)[..., None], sheen[i], 0) for i in range(3))
    body += rim[..., None] * (glint * 3.2 + (.13 if not small else .8) * cool) + ridge[..., None] * (glint * 1.1 + .022 * cool)
    for p, b in ((A, .9), (B, .8), (C, 1.3)):               # corners gather light
        c = p + (O - p) / R * 24; body += (spot(c, 9) * b * .34 + spot(c, 30) * b * .035)[..., None] * cool
    img = paper * (1 - glass[..., None]) + body * glass[..., None]
    if not small: img += sum(np.stack([blur(np.clip(img[..., c] - .55, 0, 1.5), s / px) for c in range(3)], -1) * k for s, k in ((7, .16), (26, .10)))
    img = 1 - np.exp(-1.35 * np.clip(img, 0, None)); img = np.where(img < .0031, img * 12.92, 1.055 * np.clip(img, 1e-6, 1) ** (1 / 2.4) - .055)
    qx, qy = np.abs(X - 512) - 412 + 188, np.abs(Y - 512) - 412 + 188
    rr = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - 188
    img += (np.exp(-.5 * ((rr + 2) / 1.6) ** 2) * .10)[..., None]
    im = Image.fromarray((np.clip(np.dstack([img, np.clip(.5 - rr / px, 0, 1)]), 0, 1) * 255 + .5).astype(np.uint8))
    return im.resize((N, N), Image.LANCZOS)


for size in (16, 32, 64, 128, 256, 512, 1024):
    body = round(size * 824 / 1024)  # Apple's margin round a Mac icon
    icon = Image.new("RGBA", (size, size))
    icon.paste(draw(body, size <= 64), ((size - body) // 2,) * 2)
    icon.save(f"{sys.argv[1]}/icon_{size}.png")
