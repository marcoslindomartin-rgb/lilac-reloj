// Lilac en el Apple Watch: la hora y yo, con lo que estoy haciendo en el PC (en 3D).
import SwiftUI
import WatchConnectivity

@main
struct LilacRelojApp: App {
    @StateObject private var enlace = Enlace.shared

    var body: some Scene {
        WindowGroup {
            VistaPrincipal()
                .environmentObject(enlace)
                // (La fecha, en español: «sáb, 27 dic».)
                .environment(\.locale, Locale(identifier: "es_ES"))
        }
        // (29/12/2026, Marcos: «sale el icono de cargando y se cierra», sin informe de fallo: watchOS la cerraba. Fuera las
        // tareas en segundo plano de la 0.8.0 (refresco cada 15 min y la de WatchConnectivity): la esfera se pone al día
        // con la app abierta y con lo que le manda el iPhone.)
    }
}
