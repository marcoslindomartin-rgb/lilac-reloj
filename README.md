# Lilac en el Apple Watch

App de Apple Watch para tener a Lilac (un asistente de escritorio propio) siempre a la vista en el reloj,
con el mismo avatar que tiene puesto en el PC y haciendo lo mismo que allí, a la vez.

- **Pantalla principal:**
  - la hora y debajo el avatar, animado con sus movimientos capturados, tal como lo dibuja Lilac en el PC (su
    luz, sus colores);
  - si Lilac le cuenta qué movimiento está haciendo y en qué segundo, el reloj hace el mismo, con un segundo
    de retraso como mucho;
  - debajo, lo que está haciendo (pensando, trabajando…) o, mientras habla, lo que dice;
  - con la muñeca bajada se queda quieta y tenue.
  - Tocarla: saluda. Mantener pulsado: ajustes.
- **Complicación:** su cara en la esfera (circular, de esquina, rectangular o en línea).
- **App del iPhone:** lleva dentro la del reloj (Apple no instala una app de reloj sola), le pasa la dirección
  de Lilac y le hace de puente: estado, paquete del avatar y medidas.

## Cómo llega el avatar

Lilac (en el PC) graba con su propio motor los movimientos del avatar que tenga puesto, fotograma a
fotograma, y hace un **paquete**:
- `indice.json`;
- `quieta.jpg`;
- `cara_0..2.png`;
- un `.lrj` por movimiento: «LRJ1», fps, ancho, alto, cuántas fotos, el tamaño de cada una y las fotos.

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

El código no lleva direcciones, claves ni datos personales: la dirección se escribe en el iPhone.

## Partes

| Carpeta | Qué es |
| --- | --- |
| `Watch/` | App del reloj (SwiftUI):<br>• `Enlace`: estado y paquete<br>• `Almacen`: paquetes guardados<br>• `Animador`: qué foto toca<br>• `Fotos`: descompresión por adelantado<br>• `Medidor`: fluidez y batería<br>• `Orbe`: espera |
| `Complicacion/` | Complicación (WidgetKit) con la cara del avatar |
| `iOS/` | App del iPhone: dirección y puente con el reloj (WatchConnectivity) |
| `Comun/` | Estado de Lilac (`/m/estado`) y formato del paquete |
| `herramientas/paquete-demo.py` | Paquete de prueba dibujado, para el simulador |
| `project.yml` | Proyecto (XcodeGen) |
| `.github/workflows/compilar.yml` | Compilación y prueba en GitHub Actions |
