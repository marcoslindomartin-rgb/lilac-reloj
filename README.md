# Lilac en el Apple Watch

App de Apple Watch para tener a Lilac (un asistente de escritorio propio) siempre a la vista en el reloj,
con el mismo avatar que tiene puesto en el PC y haciendo lo mismo que allí, a la vez.

- **Pantalla principal:**
  - el avatar en 3D en toda la pantalla, haciendo sus movimientos capturados, y encima, transparentes, la hora y
    la fecha;
  - si Lilac le cuenta qué movimiento está haciendo y en qué segundo, el reloj hace el mismo, con un segundo
    de retraso como mucho;
  - debajo, lo que está haciendo (pensando, trabajando…) o, mientras habla, lo que dice;
  - con la muñeca bajada, la pantalla negra (apagada) o solo la hora tenue; al girarla, vuelve y, si hacía
    rato, saluda.
  - Tocarla: saluda. Arrastrar: la gira del todo, en cualquier dirección. Corona: la acerca o la aleja. Mantener
    pulsado: ajustes.
  - El micro: dictado del reloj, que Lilac lleva al chat. Su voz suena por el altavoz mientras se la ve.
- **El 3D:** su gemelo en SceneKit, con la malla aligerada (unos 20.000 triángulos) y los mismos movimientos que
  en el PC. (Hubo también un modo de fotos grabadas; está guardado en la rama `con-fotos`.)
- **Complicación:** su cara en la esfera (circular, de esquina, rectangular o en línea).
- **App del iPhone:** lleva dentro la del reloj (Apple no instala una app de reloj sola), le pasa la dirección
  de Lilac y le hace de puente: estado, paquete del avatar y medidas.

## Cómo llega el avatar

Lilac (en el PC) graba con su propio motor los movimientos del avatar que tenga puesto, fotograma a
fotograma, y hace un **paquete**:
- `indice.json`;
- `quieta.jpg`;
- `cara_0..2.png`;
- `figura.l3d`: malla, piel y texturas pequeñas;
- un `.lrh` por movimiento: por fotograma y hueso, posición, giro y escala de su matriz de piel. Cada hueso es
  un nodo suelto que se coloca con eso. Un busto lleva un solo hueso, con su vida (mira y respira).

Lo sirve en `/m/reloj/<avatar>/…`, solo dentro de su red. El reloj lo trae directo o a través del iPhone, y lo
guarda. Al cambiar de avatar en el PC, se trae el nuevo. En este repositorio no hay ningún avatar: llegan
siempre de Lilac.

## Sin Mac y sin cuenta de desarrollador de pago

1. **Compilar:**
   - GitHub Actions compila en un Mac con XcodeGen y `xcodebuild` (gratis en repositorios públicos);
   - deja un `.ipa` firmado sin certificado, solo con sus permisos, como artefacto (`LilacReloj-ipa`);
   - además prueba la app en el simulador del reloj con un paquete de prueba dibujado y guarda capturas
     (`capturas-simulador`).
2. **Instalar:** en Windows, [WatchBridge](https://github.com/AdminZachary/WatchBridge) firma el `.ipa` con un
   Apple ID gratuito y lo instala en el iPhone y en el reloj. La firma se renueva antes de los 7 días.
3. **Configurar:** en la app del iPhone, escribir la dirección de Lilac (la de su página del móvil), «Probar» y
   «Enviar al reloj».

El reloj mide su fluidez y su batería y se lo manda a Lilac cada 5 minutos, para ajustar la calidad sin Mac.

Para que salga al girar la muñeca: en el reloj, Ajustes › General › Volver a la esfera, «Después de 1 hora».
Los avisos (mensajes, correo…) siguen llegando como siempre, por encima.

El código no lleva direcciones, claves ni datos personales: la dirección se escribe en el iPhone.

## Partes

| Carpeta | Qué es |
| --- | --- |
| `Watch/` | App del reloj (SwiftUI):<br>• `Enlace`: estado, paquete, dictado y voz<br>• `Almacen`: paquetes guardados<br>• `AvatarVisto`: el avatar que se ve y su foto quieta<br>• `Animador`: qué movimiento toca y en qué punto<br>• `Figura3D`: el gemelo 3D (SceneKit)<br>• `Voz`: su voz por el altavoz<br>• `Medidor`: fluidez y batería<br>• `Orbe`: espera |
| `Complicacion/` | Complicación (WidgetKit) con la cara del avatar |
| `iOS/` | App del iPhone:<br>• dirección y puente con el reloj (WatchConnectivity)<br>• `Flotante`: yo en 3D en una ventana flotante (imagen en imagen), con lo grabado si iOS no deja la GPU fuera de la app<br>• `FiguraMovil`, `AnimadorMovil`, `AlmacenMovil`: el 3D, los movimientos y los paquetes en el iPhone<br>• `VigiaMovil`: el estado cada 2 s<br>• `ActividadMovil`: la Live Activity y, desde la 0.8.8, la isla animada (mi postura según lo que hago y una figurita nueva cada ~1,5 s mientras la app vive; al andar, voy de un lado a otro)<br>• `FigurasIsla`: las figuritas de la isla que trae el paquete (campo `isla` del índice), listas para el estado de la Live Activity (≤ 1,8 KB cada una)<br>• `HilosMovil`: mis chats (los de mi pregunta, primero), sus frases y contestarles; mis preguntas con Sí / No / contestar / Luego<br>• `WidgetsMovil`: lo que leen los widgets (al grupo de apps) y cuándo recargarlos; `lilacreloj://flotante` |
| `iOS/Compartido/` | Lo que comparten la app y la extensión de la isla: datos de la Live Activity, sus vistas, el «Sí/No» y «Callar» (LiveActivityIntent) y «Abrir hilo»; los datos y las vistas de los widgets (`DatosWidget`, `VistasWidget`) y abrir la ventana flotante (`AbrirFlotanteLilac`) |
| `Actividad/` | Extensión de widgets del iPhone: la Live Activity en la isla dinámica, la pantalla bloqueada y StandBy; los widgets de la pantalla de inicio (pequeño y mediano) y de la bloqueada (circular, rectangular y en línea); en iOS 18, el botón «Lilac» del centro de control |
| `Comun/` | Estado de Lilac (`/m/estado`) y formato del paquete |
| `herramientas/paquete-demo.py` | Paquete de prueba dibujado (con un muñeco 3D y figuritas de la isla), para el simulador |
| `project.yml` | Proyecto (XcodeGen) |
| `.github/workflows/compilar.yml` | Compilación y prueba en GitHub Actions |
