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
        // (Mi esfera al día con la app cerrada: cada ~15 min pido el estado; y lo que mande el iPhone, al llegar.)
        .backgroundTask(.appRefresh) { _ in
            await Esfera.refrescoEnFondo()
        }
        .backgroundTask(.watchConnectivity) {
            _ = await MainActor.run { Enlace.shared }
            for _ in 0..<20 where WCSession.default.hasContentPending { try? await Task.sleep(nanoseconds: 250_000_000) }
        }
    }
}
