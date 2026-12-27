# Un paquete de prueba, dibujado (sin ningún avatar de nadie), con el mismo formato que los que hace Lilac en
# el PC: para probar la app en el simulador del reloj (GitHub Actions) sin conexión con Lilac.
#   python3 herramientas/paquete-demo.py <carpeta>
# Dos movimientos: «idle» (un orbe que respira, en bucle) y «standing-greeting» (sube, saluda y vuelve).
# Versión 2: la vuelta (36 fotos girando) y un gemelo 3D de prueba (figura.l3d + .lrh): un muñeco de
# cilindro, cabeza y brazo, con tres huesos, que se balancea y saluda. Su textura dice ARRIBA en la parte de
# arriba, para ver en las capturas si la v de las texturas va bien en SceneKit.
import json, math, os, struct, sys, io
from PIL import Image, ImageDraw

W, H, FPS = 336, 410, 15
out = sys.argv[1]
os.makedirs(out, exist_ok=True)

def foto(t, saludo=0.0, png=False, tam=(W, H), giro=None):
    im = Image.new('RGBA' if png else 'RGB', tam, (0, 0, 0, 0) if png else (0, 0, 0))
    d = ImageDraw.Draw(im)
    w, h = tam
    cx, cy = w / 2, h * 0.52 - 30 * saludo
    r = min(w, h) * 0.22 * (1 + 0.04 * math.sin(t * 2 * math.pi / 4))
    for k in range(18, 0, -1):
        a = k / 18
        col = (int(60 + 150 * (1 - a)), int(30 + 110 * (1 - a)), int(160 + 90 * (1 - a)))
        d.ellipse([cx - r * a, cy - r * a, cx + r * a, cy + r * a], fill=col)
    # el brazo del saludo
    if saludo > 0:
        ang = -math.pi / 2 + 0.5 * math.sin(t * 8) * saludo
        x1, y1 = cx + r * 0.9, cy - r * 0.2
        d.line([x1, y1, x1 + 70 * saludo * math.cos(ang) + 30, y1 + 70 * math.sin(ang)], fill=(200, 180, 255), width=10)
    # la vuelta: un ojo que da la vuelta al orbe (delante, grande; detrás, no se ve)
    if giro is not None:
        x = cx - r * 0.8 * math.sin(giro)
        if math.cos(giro) > 0:
            e = 14 * math.cos(giro)
            d.ellipse([x - e, cy - 14, x + e, cy + 14], fill=(240, 240, 255))
    # el anillo
    d.ellipse([cx - r * 1.4, h * 0.86 - 10, cx + r * 1.4, h * 0.86 + 10], outline=(150, 210, 255), width=3)
    b = io.BytesIO()
    im.save(b, 'PNG' if png else 'JPEG', quality=82)
    return b.getvalue()

def lrj(fotos):
    head = b'LRJ1' + struct.pack('<HHHI', FPS, W, H, len(fotos)) + b''.join(struct.pack('<I', len(f)) for f in fotos)
    return head + b''.join(fotos)

# ---- El gemelo 3D de prueba ----
def qmul(a, b):
    ax, ay, az, aw = a; bx, by, bz, bw = b
    return (aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx, aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz)

def qeje(eje, ang):
    s = math.sin(ang / 2)
    return (eje[0] * s, eje[1] * s, eje[2] * s, math.cos(ang / 2))

def qrot(q, v):
    x, y, z, w = qmul(qmul(q, (v[0], v[1], v[2], 0)), (-q[0], -q[1], -q[2], q[3]))
    return (x, y, z)

def alrededor(q, p):
    # Girar q alrededor del punto p: (giro, p - giro·p).
    r = qrot(q, p)
    return (q, (p[0] - r[0], p[1] - r[1], p[2] - r[2]))

def compone(a, b):
    (qa, ta), (qb, tb) = a, b
    r = qrot(qa, tb)
    return (qmul(qa, qb), (r[0] + ta[0], r[1] + ta[1], r[2] + ta[2]))

ID = ((0, 0, 0, 1), (0, 0, 0))
CINTURA, HOMBRO = (0, 0.6, 0), (0.3, 1.1, 0)

def huesos(balanceo, brazo):
    tronco = alrededor(qeje((0, 1, 0), balanceo), CINTURA)
    b = compone(tronco, alrededor(qeje((0, 0, 1), brazo), HOMBRO))
    return [ID, tronco, b]

def lrh(frames):
    datos = b''.join(struct.pack('<8f', t[0], t[1], t[2], q[0], q[1], q[2], q[3], 1.0) for f in frames for (q, t) in f)
    return b'LRH1' + struct.pack('<HHI', FPS, 3, len(frames)) + datos

def figura():
    P, N, U, J, Wt, I = [], [], [], [], [], []
    def vert(p, n, uv, pesos):
        P.append(p); N.append(n); U.append(uv)
        js = sorted(pesos.items(), key=lambda kv: -kv[1])[:4] + [(0, 0.0)] * 4
        J.append([k for k, _ in js[:4]]); Wt.append([v for _, v in js[:4]])
        return len(P) - 1
    ALTO = 1.65
    # el cuerpo: un cilindro
    seg, anillos = 20, 10
    for a in range(anillos + 1):
        y = 1.2 * a / anillos
        k = min(1, max(0, (y - 0.45) / 0.3))
        for s in range(seg + 1):
            ang = 2 * math.pi * s / seg
            vert((0.25 * math.sin(ang), y, 0.25 * math.cos(ang)), (math.sin(ang), 0, math.cos(ang)), (s / seg, 1 - y / ALTO), {0: 1 - k, 1: k})
    for a in range(anillos):
        for s in range(seg):
            i = a * (seg + 1) + s
            I += [i, i + 1, i + seg + 1, i + 1, i + seg + 2, i + seg + 1]
    # la cabeza: una esfera
    base = len(P)
    lat, lon = 10, 16
    for a in range(lat + 1):
        th = math.pi * a / lat
        for s in range(lon + 1):
            ph = 2 * math.pi * s / lon
            n = (math.sin(th) * math.sin(ph), math.cos(th), math.sin(th) * math.cos(ph))
            p = (0.2 * n[0], 1.42 + 0.2 * n[1], 0.2 * n[2])
            vert(p, n, (s / lon, 1 - p[1] / ALTO), {1: 1.0})
    for a in range(lat):
        for s in range(lon):
            i = base + a * (lon + 1) + s
            I += [i, i + lon + 1, i + 1, i + 1, i + lon + 1, i + lon + 2]
    # el brazo: una caja colgando del hombro
    x0, x1, y0, y1, z0, z1 = 0.26, 0.36, 0.55, 1.12, -0.05, 0.05
    caras = [((1, 0, 0), [(x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)]), ((-1, 0, 0), [(x0, y0, z1), (x0, y1, z1), (x0, y1, z0), (x0, y0, z0)]),
             ((0, 0, 1), [(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)]), ((0, 0, -1), [(x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0)]),
             ((0, 1, 0), [(x0, y1, z0), (x0, y1, z1), (x1, y1, z1), (x1, y1, z0)]), ((0, -1, 0), [(x0, y0, z1), (x0, y0, z0), (x1, y0, z0), (x1, y0, z1)])]
    for n, vs in caras:
        b0 = len(P)
        for v in vs: vert(v, n, (0.9, 1 - v[1] / ALTO), {2: 1.0})
        I += [b0, b0 + 1, b0 + 2, b0, b0 + 2, b0 + 3]
    # la textura: ARRIBA arriba, rayas abajo
    tex = Image.new('RGB', (256, 256), (40, 30, 70))
    d = ImageDraw.Draw(tex)
    d.rectangle([0, 0, 256, 90], fill=(200, 170, 255))
    for x in range(0, 256, 64): d.text((x + 8, 30), 'ARRIBA', fill=(30, 20, 60))
    for y in range(140, 256, 24): d.rectangle([0, y, 256, y + 10], fill=(110, 200, 255))
    tb = io.BytesIO(); tex.save(tb, 'JPEG', quality=88)
    V = len(P)
    trozos = {
        'pos': b''.join(struct.pack('<3f', *p) for p in P), 'nor': b''.join(struct.pack('<3f', *n) for n in N),
        'uv': b''.join(struct.pack('<2f', *u) for u in U), 'ji': b''.join(struct.pack('<4H', *j) for j in J),
        'jw': b''.join(struct.pack('<4f', *w) for w in Wt), 'idx': struct.pack(f'<{len(I)}H', *I), 'color': tb.getvalue(), 'relieve': None,
    }
    partes, binario = {}, b''
    for k, v in trozos.items():
        if v is None: partes[k] = None; continue
        partes[k] = [len(binario), len(v)]
        binario += v + b'\0' * ((4 - len(v) % 4) % 4)
    xs = [p[0] for p in P]; ys = [p[1] for p in P]; zs = [p[2] for p in P]
    info = {'v': 1, 'verts': V, 'tris': len(I) // 3, 'huesos': 3, 'nombres': ['raiz', 'tronco', 'brazo'], 'idx': 16,
            'bb': [min(xs), min(ys), min(zs), max(xs), max(ys), max(zs)], 'partes': partes, 'coinciden': True, 'uvArriba': True}
    js = json.dumps(info).encode()
    js += b' ' * ((4 - len(js) % 4) % 4)
    return b'L3D1' + struct.pack('<I', len(js)) + js + binario, V, len(I) // 3

clips = []
def clip(id, fotos, bucle, sale, frames3d):
    b = lrj(fotos)
    open(os.path.join(out, id + '.lrj'), 'wb').write(b)
    h = lrh(frames3d)
    open(os.path.join(out, id + '.lrh'), 'wb').write(h)
    clips.append({'id': id, 'n': len(fotos), 'dur': round(len(fotos) / FPS, 3), 'bucle': bucle, 'entra': not bucle, 'sale': sale,
                  'idaVuelta': False, 'archivo': id + '.lrj', 'bytes': len(b), 'hash': None, 'huesos': id + '.lrh', 'huesosBytes': len(h)})

n = 4 * FPS
clip('idle', [foto(i / FPS) for i in range(n)], True, False, [huesos(0.25 * math.sin(2 * math.pi * i / n), 0.1 * math.sin(2 * math.pi * i / n)) for i in range(n)])
n = 3 * FPS
def saludo3d(i):
    k = math.sin(math.pi * i / (n - 1))
    return huesos(0, k * (2.5 + 0.35 * math.sin(i / FPS * 9)))
clip('standing-greeting', [foto(i / FPS, saludo=math.sin(math.pi * i / (n - 1))) for i in range(n)], False, True, [saludo3d(i) for i in range(n)])
open(os.path.join(out, 'quieta.jpg'), 'wb').write(foto(0))
for i in range(3):
    open(os.path.join(out, f'cara_{i}.png'), 'wb').write(foto(i * 0.25, png=True, tam=(160, 160)))
vb = lrj([foto(0, giro=2 * math.pi * i / 36) for i in range(36)])
open(os.path.join(out, 'vuelta.lrj'), 'wb').write(vb)
fb, V, T = figura()
open(os.path.join(out, 'figura.l3d'), 'wb').write(fb)
ind = {'version': 2, 'fps': FPS, 'w': W, 'h': H, 'cuerpo': True, 'quieta': 'quieta.jpg', 'caras': [f'cara_{i}.png' for i in range(3)],
       'clips': clips, 'vuelta': {'archivo': 'vuelta.lrj', 'n': 36, 'bytes': len(vb)},
       'figura': {'archivo': 'figura.l3d', 'bytes': len(fb), 'huesos': 3, 'tris': T, 'verts': V},
       'bytes': sum(c['bytes'] + c['huesosBytes'] for c in clips) + len(vb) + len(fb), 'clave': 'demo'}
json.dump(ind, open(os.path.join(out, 'indice.json'), 'w'), indent=1)
print('paquete de prueba:', len(clips), 'movimientos, figura de', T, 'triángulos,', ind['bytes'], 'bytes')
