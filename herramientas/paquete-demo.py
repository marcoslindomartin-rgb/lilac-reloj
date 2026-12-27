# Un paquete de prueba, dibujado (sin ningún avatar de nadie), con el mismo formato que los que hace Lilac en
# el PC: para probar la app en el simulador del reloj (GitHub Actions) sin conexión con Lilac.
#   python3 herramientas/paquete-demo.py <carpeta>
# Dos movimientos: «idle» (un orbe que respira, en bucle) y «standing-greeting» (sube, saluda y vuelve).
import json, math, os, struct, sys, io
from PIL import Image, ImageDraw

W, H, FPS = 336, 410, 15
out = sys.argv[1]
os.makedirs(out, exist_ok=True)

def foto(t, saludo=0.0, png=False, tam=(W, H)):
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
    # el anillo
    d.ellipse([cx - r * 1.4, h * 0.86 - 10, cx + r * 1.4, h * 0.86 + 10], outline=(150, 210, 255), width=3)
    b = io.BytesIO()
    im.save(b, 'PNG' if png else 'JPEG', quality=82)
    return b.getvalue()

def lrj(fotos):
    head = b'LRJ1' + struct.pack('<HHHI', FPS, W, H, len(fotos)) + b''.join(struct.pack('<I', len(f)) for f in fotos)
    return head + b''.join(fotos)

clips = []
def clip(id, fotos, bucle, sale):
    b = lrj(fotos)
    open(os.path.join(out, id + '.lrj'), 'wb').write(b)
    clips.append({'id': id, 'n': len(fotos), 'dur': round(len(fotos) / FPS, 3), 'bucle': bucle, 'entra': not bucle, 'sale': sale,
                  'idaVuelta': False, 'archivo': id + '.lrj', 'bytes': len(b), 'hash': None})

clip('idle', [foto(i / FPS) for i in range(4 * FPS)], True, False)
n = 3 * FPS
clip('standing-greeting', [foto(i / FPS, saludo=math.sin(math.pi * i / (n - 1))) for i in range(n)], False, True)
open(os.path.join(out, 'quieta.jpg'), 'wb').write(foto(0))
for i in range(3):
    open(os.path.join(out, f'cara_{i}.png'), 'wb').write(foto(i * 0.25, png=True, tam=(160, 160)))
ind = {'version': 1, 'fps': FPS, 'w': W, 'h': H, 'cuerpo': True, 'quieta': 'quieta.jpg', 'caras': [f'cara_{i}.png' for i in range(3)],
       'clips': clips, 'bytes': sum(c['bytes'] for c in clips), 'clave': 'demo'}
json.dump(ind, open(os.path.join(out, 'indice.json'), 'w'), indent=1)
print('paquete de prueba:', len(clips), 'movimientos,', ind['bytes'], 'bytes')
