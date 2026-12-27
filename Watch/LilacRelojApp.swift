// Lilac en el Apple Watch: la hora y yo, con lo que estoy haciendo en el PC (en fotos o en 3D).
import SwiftUI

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
    }
}
