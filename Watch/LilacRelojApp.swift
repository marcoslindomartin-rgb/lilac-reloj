// Lilac en el Apple Watch: la hora y yo, con lo que estoy haciendo en el PC.
import SwiftUI

@main
struct LilacRelojApp: App {
    @StateObject private var enlace = Enlace.shared

    var body: some Scene {
        WindowGroup {
            VistaPrincipal()
                .environmentObject(enlace)
        }
    }
}
