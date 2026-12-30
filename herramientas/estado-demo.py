# El estado de prueba del «PC» (lo que da Lilac en GET /m/estado?reloj=1), para las capturas del iPhone en el simulador
# (30/12/2026, la isla animada): lo que hago, si hablo (y qué digo) y si te he dejado una pregunta. Sin datos de nadie.
# El servidor de prueba (python -m http.server) lo lee de nuevo en cada petición: basta con volver a escribirlo.
#   python3 herramientas/estado-demo.py <carpeta del servidor> <modo> [--dice "texto"] [--pregunta]
import argparse, json, os, time

a = argparse.ArgumentParser()
a.add_argument('raiz')
a.add_argument('modo', help='thinking, tool, typing, writing, done, error o idle')
a.add_argument('--dice', help='lo que estoy diciendo (mis subtítulos)')
a.add_argument('--pregunta', action='store_true', help='con una pregunta mía sin contestar')
o = a.parse_args()

ahora = time.time() * 1000
preguntas = [{'sid': 'prueba-1', 'chat': 'Repaso del plan', 'tipo': 'permiso', 'texto': '¿Sigo con el siguiente paso del plan?',
              'at': ahora - 150000, 'responder': True}] if o.pregunta else []
reloj = {'mov': None, 'paquete': {'avatar': 'demo', 'listo': True, 'clave': 'demo'}, 'pensando': o.modo == 'thinking',
         'resumen': {'tareas': 3, 'minutos': 95, 'haciendo': ['Repaso del plan'], 'sinContestar': len(preguntas)},
         'preguntas': preguntas}
if o.dice:
    reloj['dice'] = {'texto': o.dice, 'hace': 1}
estado = {'estado': {'mode': o.modo, 'tool': 'Bash' if o.modo == 'tool' else None, 'titulo': 'Repaso del plan'},
          'avatar': 'demo', 'reloj': reloj, 'voces': []}
os.makedirs(os.path.join(o.raiz, 'm'), exist_ok=True)
with open(os.path.join(o.raiz, 'm', 'estado'), 'w', encoding='utf-8') as f:
    json.dump(estado, f, ensure_ascii=False)
print('estado de prueba:', o.modo, '· hablando' if o.dice else '', '· con pregunta' if o.pregunta else '')
