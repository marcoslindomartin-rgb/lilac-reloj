// La pantalla: la hora arriba, yo (el avatar que tengas puesto en el PC, haciendo lo mismo que allí) y debajo
// lo que hago o lo que digo. Con la muñeca bajada me quedo quieta y tenue, y la hora sigue.
// Tocarme: saludo. Mantener pulsado: ajustes.
import SwiftUI
import UIKit

struct VistaPrincipal: View {
    @EnvironmentObject var enlace: Enlace
    @Environment(\.isLuminanceReduced) private var atenuada
    @Environment(\.scenePhase) private var fase
    @State private var ajustes = false
    @State private var animador = Animador()
    @State private var avatarAnimado = ""

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let f = enlace.fotos {
                if atenuada {
                    if let q = f.quieta { foto(q).opacity(0.45) }
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / Double(max(1, f.indice.fps)))) { ctx in
                        if let img = cuadro(ctx.date, f) { foto(img) }
                    }
                }
            } else {
                Orbe(texto: textoEspera, progreso: progresoEspera)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.top, 30)
            }
            VStack(spacing: 0) {
                TimelineView(.everyMinute) { ctx in
                    Text(ctx.date, format: .dateTime.hour().minute())
                        .font(.system(size: 40, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(atenuada ? Color.gray : Color(red: 0.78, green: 0.66, blue: 1.0))
                        .shadow(color: .black, radius: 3)
                }
                Spacer()
                pie
                    .opacity(atenuada ? 0.5 : 1)
            }
            .padding(.vertical, 2)
        }
        .contentShape(Rectangle())
        .onTapGesture { if let f = enlace.fotos { animador.tocar(f) } }
        .onLongPressGesture { ajustes = true }
        .sheet(isPresented: $ajustes) { VistaAjustesReloj().environmentObject(enlace) }
        .onChange(of: fase) { _, nueva in if nueva == .active { Medidor.shared.reanudar() } }
        .task(id: atenuada) {
            // Cada segundo mientras me ves (para ir a la vez que el PC); con la muñeca bajada, cada minuto.
            while !Task.isCancelled {
                await enlace.actualizar()
                if let f = enlace.fotos, !atenuada {
                    animador.seguir(enlace.estado?.reloj?.mov, recibido: enlace.ultima ?? Date(), fotos: f)
                    Medidor.shared.quizaInformar(enlace, avatar: f.avatar, fpsPaquete: f.indice.fps)
                }
                try? await Task.sleep(nanoseconds: UInt64((atenuada ? 60 : 1) * 1_000_000_000))
            }
        }
    }

    private func foto(_ img: UIImage) -> some View {
        Image(uiImage: img)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 14)
            .ignoresSafeArea(edges: .bottom)
    }

    private func cuadro(_ fecha: Date, _ f: Fotos) -> UIImage? {
        if avatarAnimado != f.avatar {
            // Otro avatar: empieza en su reposo.
            DispatchQueue.main.async { avatarAnimado = f.avatar; animador = Animador() }
        }
        guard let c = animador.cuadro(fecha, fotos: f, sigoAlPC: enlace.sigoAlPC) else { return f.quieta }
        Medidor.shared.cuadro()
        let rev = animador.toma?.rev ?? false
        return f.imagen(c.clip, c.i, adelante: rev ? -1 : 1) ?? f.quieta
    }

    /// Debajo: lo que digo (mientras lo digo) o lo que hago.
    @ViewBuilder private var pie: some View {
        if let d = enlace.estado?.reloj?.dice?.texto, !d.isEmpty {
            Text(d)
                .font(.footnote)
                .lineLimit(3)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
        } else {
            Text(Lilac.frase(enlace.estado))
                .font(.footnote)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.black.opacity(0.6), in: Capsule())
        }
    }

    private var textoEspera: String {
        if enlace.direccion.isEmpty { return "Abre Lilac en el iPhone y envía la dirección al reloj" }
        if let t = enlace.trayendo { return "Trayendo tu avatar… \(t.hechos)/\(t.total)" }
        if enlace.preparandoEnPC != nil { return "Preparando tu avatar en el PC…" }
        if enlace.estado == nil { return "Buscando a Lilac…" }
        return "Esperando tu avatar…"
    }

    private var progresoEspera: Double? {
        if let t = enlace.trayendo, t.total > 0 { return Double(t.hechos) / Double(t.total) }
        return enlace.preparandoEnPC
    }
}

struct VistaAjustesReloj: View {
    @EnvironmentObject var enlace: Enlace
    @State private var texto = ""

    var body: some View {
        Form {
            Section("Dirección de Lilac") {
                TextField("https://…", text: $texto)
            }
            Button("Guardar") { enlace.guardar(texto) }
            Section {
                if !enlace.via.isEmpty {
                    Text("Conectada (\(enlace.via))")
                } else {
                    Text("Sin conexión. La dirección se manda desde la app del iPhone.")
                }
                if let f = enlace.fotos { Text("Avatar: \(f.avatar)") }
                if let t = enlace.trayendo { Text("Trayendo: \(t.hechos)/\(t.total)") }
                Text(String(format: "Fluidez: %.0f fotos/s", Medidor.shared.fps))
            }
            .font(.footnote)
        }
        .onAppear { texto = enlace.direccion }
    }
}
