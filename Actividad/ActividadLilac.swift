// La extensión de widgets del iPhone (28/12/2026): mi Live Activity, en la isla dinámica, en la pantalla bloqueada y
// en StandBy (y, en watchOS 11 o después, en la pila del reloj, que la toma sola). La empieza y la pone al día la app
// (ActividadMovil); aquí solo se dibuja (iOS/Compartido/VistasIsla.swift). Los botones «Sí» y «No» son un
// LiveActivityIntent: los ejecuta la app, sin abrirse.
// (29/12/2026) Y mis widgets de la pantalla de inicio y de la bloqueada y, en iOS 18, el botón «Lilac» del centro de
// control (WidgetsLilac.swift).
// (30/12/2026) La isla animada (mi figurita, que anda y cambia con lo que hago), «Callar» y «Abrir hilo»: todo en las
// vistas de iOS/Compartido/VistasIsla.swift; la animación la marca la app con cada estado nuevo.
import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ExtensionIslaLilac: WidgetBundle {
    var body: some Widget {
        ActividadLilac()
        WidgetInicioLilac()
        WidgetBloqueoLilac()
        if #available(iOS 18.0, *) {
            ControlLilac()
        }
    }
}

/// (29/12/2026) Tocar el aviso: el hilo de mi pregunta (o la lista de hilos). (30/12/2026) Sin pregunta, el del chat en
/// el que trabajo, si la app lo sabe.
func enlaceHilo(_ e: AtributosLilac.ContentState) -> URL? {
    DatosWidget.enlace(sid: e.hiloParaAbrir)
}

struct ActividadLilac: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AtributosLilac.self) { ctx in
            // La pantalla bloqueada y StandBy (que la agranda: todo va en tamaños relativos y en una tarjeta oscura).
            VistaBloqueoLilac(estado: ctx.state, caducada: ctx.isStale)
                .activityBackgroundTint(ColoresIsla.fondo.opacity(0.92))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(enlaceHilo(ctx.state))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { IslaIzquierda(estado: ctx.state) }
                DynamicIslandExpandedRegion(.center) { IslaCentro(estado: ctx.state) }
                DynamicIslandExpandedRegion(.trailing) { IslaDerecha(estado: ctx.state) }
                DynamicIslandExpandedRegion(.bottom) { IslaAbajo(estado: ctx.state, caducada: ctx.isStale) }
            } compactLeading: {
                IslaCompactaIzquierda(estado: ctx.state)
            } compactTrailing: {
                IslaCompactaDerecha(estado: ctx.state)
            } minimal: {
                IslaMinima(estado: ctx.state)
            }
            .keylineTint(ColoresIsla.lila)
            .widgetURL(enlaceHilo(ctx.state))
        }
    }
}
