# Mis avatares de prueba (ninguno de verdad): la lista que da Lilac en /m/reloj/avatares y sus miniaturas
# (/avatares/miniaturas/<id>.png, orbes de colores dibujados), para las capturas de la app del iPhone en el simulador.
# Uno se queda sin miniatura, para ver cómo queda cuando falta.
#   python3 herramientas/avatares-demo.py <carpeta del servidor>
import json, os, sys
from PIL import Image, ImageDraw

raiz = sys.argv[1]
AVATARES = [
    ('demo', 'Muñeco de prueba', True, True, (127, 119, 221)),
    ('orbe-azul', 'Orbe azul', False, False, (70, 140, 230)),
    ('orbe-verde', 'Orbe verde', False, False, (40, 170, 130)),
    ('orbe-ambar', 'Orbe ámbar', False, True, (235, 160, 50)),
    ('orbe-rosa', 'Orbe rosa', False, False, (220, 100, 170)),
    ('sin-miniatura', 'Sin miniatura', False, True, None),
]

os.makedirs(os.path.join(raiz, 'm', 'reloj'), exist_ok=True)
carpeta = os.path.join(raiz, 'avatares', 'miniaturas')
os.makedirs(carpeta, exist_ok=True)

for ident, _, _, _, color in AVATARES:
    if color is None:
        continue
    lado = 256
    im = Image.new('RGBA', (lado, lado), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    cx, cy, r = lado / 2, lado * 0.5, lado * 0.34
    for k in range(40, 0, -1):
        a = k / 40
        c = tuple(min(255, int(v * (0.45 + 0.55 * a) + 200 * (1 - a) ** 2)) for v in color)
        d.ellipse([cx - r * a - 6 * (1 - a), cy - r * a - 6 * (1 - a), cx + r * a - 6 * (1 - a), cy + r * a - 6 * (1 - a)], fill=c + (255,))
    d.ellipse([cx - r * 1.35, lado * 0.86 - 8, cx + r * 1.35, lado * 0.86 + 8], outline=(150, 210, 255, 210), width=3)
    im.save(os.path.join(carpeta, ident + '.png'))

with open(os.path.join(raiz, 'm', 'reloj', 'avatares'), 'w', encoding='utf-8') as f:
    json.dump({'avatares': [{'id': i, 'nombre': n, 'actual': a, 'cuerpo': c} for i, n, a, c, _ in AVATARES]}, f, ensure_ascii=False)
print('avatares de prueba:', len(AVATARES))
