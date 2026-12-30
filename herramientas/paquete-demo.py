# Un paquete de prueba, dibujado (sin ningún avatar de nadie), con el mismo formato que los que hace Lilac en
# el PC: para probar la app en el simulador del reloj (GitHub Actions) sin conexión con Lilac.
#   python3 herramientas/paquete-demo.py <carpeta>
# Un gemelo 3D de prueba (figura.l3d + un .lrh por movimiento): un muñeco de cilindro, cabeza y brazo, con tres
# huesos, que se balancea («idle», en bucle) y saluda («standing-greeting»). Su textura dice ARRIBA en la parte
# de arriba, para ver en las capturas si la v de las texturas va bien en SceneKit. Y la foto quieta y las caras.
import json, math, os, struct, sys, io
from PIL import Image, ImageDraw

W, H, FPS = 336, 410, 15
out = sys.argv[1]
os.makedirs(out, exist_ok=True)

def foto(t, png=False, tam=(W, H)):
    # La foto quieta y las caras: un orbe lila con su anillo.
    im = Image.new('RGBA' if png else 'RGB', tam, (0, 0, 0, 0) if png else (0, 0, 0))
    d = ImageDraw.Draw(im)
    w, h = tam
    cx, cy = w / 2, h * 0.52
    r = min(w, h) * 0.22 * (1 + 0.04 * math.sin(t * 2 * math.pi / 4))
    for k in range(18, 0, -1):
        a = k / 18
        col = (int(60 + 150 * (1 - a)), int(30 + 110 * (1 - a)), int(160 + 90 * (1 - a)))
        d.ellipse([cx - r * a, cy - r * a, cx + r * a, cy + r * a], fill=col)
    d.ellipse([cx - r * 1.4, h * 0.86 - 10, cx + r * 1.4, h * 0.86 + 10], outline=(150, 210, 255), width=3)
    b = io.BytesIO()
    im.save(b, 'PNG' if png else 'JPEG', quality=82)
    return b.getvalue()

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
    cabeza = []
    lat, lon = 10, 16
    for a in range(lat + 1):
        th = math.pi * a / lat
        for s in range(lon + 1):
            ph = 2 * math.pi * s / lon
            n = (math.sin(th) * math.sin(ph), math.cos(th), math.sin(th) * math.cos(ph))
            p = (0.2 * n[0], 1.42 + 0.2 * n[1], 0.2 * n[2])
            cabeza.append((vert(p, n, (s / lon, 1 - p[1] / ALTO), {1: 1.0}), n))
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
    # un gesto de prueba (versión 8): «sonrisa» hincha la cabeza un 30 %
    trozos['g_sonrisa_i'] = struct.pack(f'<{len(cabeza)}H', *[i for i, _ in cabeza])
    trozos['g_sonrisa_d'] = b''.join(struct.pack('<3f', 0.06 * n[0], 0.06 * n[1], 0.06 * n[2]) for _, n in cabeza)
    partes, binario = {}, b''
    for k, v in trozos.items():
        if v is None: partes[k] = None; continue
        partes[k] = [len(binario), len(v)]
        binario += v + b'\0' * ((4 - len(v) % 4) % 4)
    xs = [p[0] for p in P]; ys = [p[1] for p in P]; zs = [p[2] for p in P]
    info = {'v': 1, 'verts': V, 'tris': len(I) // 3, 'huesos': 3, 'nombres': ['raiz', 'tronco', 'brazo'], 'idx': 16,
            'bb': [min(xs), min(ys), min(zs), max(xs), max(ys), max(zs)], 'partes': partes, 'coinciden': True, 'uvArriba': True, 'gestos': {'sonrisa': len(cabeza)}}
    js = json.dumps(info).encode()
    js += b' ' * ((4 - len(js) % 4) % 4)
    return b'L3D1' + struct.pack('<I', len(js)) + js + binario, V, len(I) // 3

clips = []
def clip(id, bucle, sale, frames3d):
    h = lrh(frames3d)
    open(os.path.join(out, id + '.lrh'), 'wb').write(h)
    clips.append({'id': id, 'n': len(frames3d), 'dur': round(len(frames3d) / FPS, 3), 'bucle': bucle, 'entra': not bucle, 'sale': sale,
                  'idaVuelta': False, 'archivo': None, 'bytes': 0, 'hash': None, 'huesos': id + '.lrh', 'huesosBytes': len(h)})

n = 4 * FPS
clip('idle', True, False, [huesos(0.25 * math.sin(2 * math.pi * i / n), 0.1 * math.sin(2 * math.pi * i / n)) for i in range(n)])
n = 3 * FPS
def saludo3d(i):
    k = math.sin(math.pi * i / (n - 1))
    return huesos(0, k * (2.5 + 0.35 * math.sin(i / FPS * 9)))
clip('standing-greeting', False, True, [saludo3d(i) for i in range(n)])
open(os.path.join(out, 'quieta.jpg'), 'wb').write(foto(0))
for i in range(3):
    open(os.path.join(out, f'cara_{i}.png'), 'wb').write(foto(i * 0.25, png=True, tam=(160, 160)))
fb, V, T = figura()
open(os.path.join(out, 'figura.l3d'), 'wb').write(fb)

# ---- (30/12/2026) Las figuritas de la isla dinámica del iPhone (el campo «isla» del índice): un muñeco lila dibujado,
# JPEG de 64×64 sobre negro, por postura. «anda» mira a la derecha (la app lo voltea al ir a la izquierda). Las de
# «celebra» llevan confeti y van con mucha calidad, para que pesen más de 1,8 KB y la app tenga que recomprimirlas.
LADO, K = 64, 4

def figurita(postura, i):
    # (Lienzo algo mayor que el muñeco: arriba queda sitio para los puntos de pensar, la interrogación y las zetas.)
    S = LADO * K * 5 // 4
    im = Image.new('RGB', (S, S), (0, 0, 0))
    d = ImageDraw.Draw(im)
    lila, oscuro, claro, blanco = (170, 140, 255), (95, 65, 180), (225, 212, 255), (245, 240, 255)
    cx, suelo, salto, inclina, mira = S / 2, S * 0.94, 0, 0, 0
    brazos = ((-40, 70), (40, 70))   # manos respecto a los hombros
    piernas = (0, 0)                 # ángulo de cada pierna (grados)
    boca, ojos = 4, 'abiertos'
    if postura == 'reposo':
        salto = (0, 3)[i % 2]
    elif postura == 'anda':
        a = (24, 0, -24, 0)[i % 4]
        piernas, mira, salto = (a, -a), 12, (0, -5, 0, -5)[i % 4]
        brazos = ((-14 - a, 66), (14 + a, 66))
        inclina = 6
    elif postura == 'habla':
        boca = (4, 16, 9)[i % 3]
        brazos = ((-40, 70), (52, (-10, 6, -4)[i % 3]))
    elif postura == 'piensa':
        brazos = ((-40, 70), (6, 8))
        mira, ojos = -8, 'arriba'
    elif postura == 'celebra':
        brazos = ((-56, -64), (56, -64))
        salto, boca = (0, -22, -10)[i % 3], 14
    elif postura == 'duda':
        brazos = ((-40, 70), (8, -52))
        inclina, ojos = (-10, -6)[i % 2], 'duda'
    elif postura == 'duerme':
        ojos, boca, inclina, salto = 'cerrados', 3, 14, 6
    y0 = salto
    cadera, hombro, cabeza = suelo - 70 + y0, suelo - 150 + y0, suelo - 192 + y0
    hx = cx + inclina
    # el confeti
    if postura == 'celebra':
        rnd = __import__('random').Random(7 + i)
        for _ in range(70):
            x, y, r = rnd.uniform(0, S), rnd.uniform(0, S * 0.75), rnd.uniform(3, 7)
            d.ellipse([x - r, y - r, x + r, y + r], fill=(rnd.randint(80, 255), rnd.randint(80, 255), rnd.randint(80, 255)))
    # las piernas (al andar, las dos desde el mismo sitio, como vistas de lado)
    for k, sx in enumerate((-4, 4) if postura == 'anda' else (-14, 14)):
        ang = math.radians(piernas[k])
        d.line([(cx + sx, cadera), (cx + sx + 62 * math.sin(ang), cadera + 62 * math.cos(ang))], fill=oscuro, width=16)
    # el cuerpo
    d.rounded_rectangle([cx - 34 + inclina / 2, hombro - 6, cx + 34 + inclina / 2, cadera + 8], radius=26, fill=lila)
    # los brazos
    for k, sx in enumerate((-30, 30)):
        bx, by = cx + sx + inclina / 2, hombro + 10
        mx, my = brazos[k]
        d.line([(bx, by), (bx + mx, by + my)], fill=lila, width=14)
        d.ellipse([bx + mx - 9, by + my - 9, bx + mx + 9, by + my + 9], fill=claro)
    # la cabeza
    d.ellipse([hx - 44, cabeza - 44, hx + 44, cabeza + 44], fill=claro, outline=lila, width=6)
    ex, ey = hx + mira, cabeza - 4 - (8 if ojos == 'arriba' else 0)
    for sx in (-16, 16):
        if ojos == 'cerrados':
            d.arc([ex + sx - 9, ey - 6, ex + sx + 9, ey + 8], 20, 160, fill=oscuro, width=5)
        else:
            d.ellipse([ex + sx - 6, ey - 8, ex + sx + 6, ey + 8], fill=oscuro)
    if ojos == 'duda':
        d.line([(ex + 6, ey - 20), (ex + 26, ey - 26)], fill=oscuro, width=5)
    d.ellipse([ex - 9, cabeza + 18 - boca / 2, ex + 9, cabeza + 18 + boca / 2], fill=oscuro)
    # lo que va por encima: los puntos de pensar, la interrogación y las zetas (con trazos, sin letras)
    if postura == 'piensa':
        for k in range(2 + i % 2):
            r = 6 + 3 * k
            px, py = hx + 54 + 22 * k, cabeza - 50 - 22 * k
            d.ellipse([px - r, py - r, px + r, py + r], fill=blanco)
    if postura == 'duda':
        qx, qy = hx + 62, cabeza - 70
        d.arc([qx - 20, qy - 22, qx + 20, qy + 18], 180, 90, fill=(255, 170, 60), width=9)
        d.line([(qx, qy + 18), (qx, qy + 34)], fill=(255, 170, 60), width=9)
        d.ellipse([qx - 6, qy + 44, qx + 6, qy + 56], fill=(255, 170, 60))
    if postura == 'duerme':
        for k in range(2):
            z, zx, zy = 16 + 6 * k, hx + 50 + 26 * k, cabeza - 50 - 30 * k - 8 * (i % 2)
            d.line([(zx, zy), (zx + z, zy), (zx, zy + z), (zx + z, zy + z)], fill=blanco, width=5)
    filtro = Image.Resampling.LANCZOS if hasattr(Image, 'Resampling') else Image.LANCZOS
    b = io.BytesIO()
    im.resize((LADO, LADO), filtro).save(b, 'JPEG', quality=97 if postura == 'celebra' else 85)
    return b.getvalue()

POSTURAS = {'reposo': 2, 'anda': 4, 'habla': 3, 'piensa': 2, 'celebra': 3, 'duda': 2, 'duerme': 2}
isla = {}
for p, n in POSTURAS.items():
    isla[p] = []
    for i in range(n):
        nombre = f'isla_{p}_{i}.jpg'
        open(os.path.join(out, nombre), 'wb').write(figurita(p, i))
        isla[p].append(nombre)
# (Pruebas de la tolerancia de la app: una figurita que el «PC» no tiene y una postura que no es una lista. La app tiene
# que seguir sacando el avatar y la isla con lo demás.)
isla['duerme'].append('isla_duerme_9.jpg')
isla['rara'] = 5

ind = {'version': 4, 'fps': FPS, 'cuerpo': True, 'quieta': 'quieta.jpg', 'caras': [f'cara_{i}.png' for i in range(3)], 'clips': clips,
       'figura': {'archivo': 'figura.l3d', 'bytes': len(fb), 'huesos': 3, 'tris': T, 'verts': V},
       'bytes': sum(c['huesosBytes'] for c in clips) + len(fb), 'clave': 'demo', 'isla': isla}
json.dump(ind, open(os.path.join(out, 'indice.json'), 'w'), indent=1)
pesos = {p: max(os.path.getsize(os.path.join(out, f)) for f in isla[p] if os.path.exists(os.path.join(out, f))) for p in POSTURAS}
print('paquete de prueba:', len(clips), 'movimientos, figura de', T, 'triángulos,', ind['bytes'], 'bytes; figuritas de la isla (lo que pesa la mayor):', pesos)
