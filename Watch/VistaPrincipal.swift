// La pantalla: yo en 3D (el avatar que tengas puesto en el PC, haciendo lo mismo que allí), encima la hora y
// la fecha, y debajo lo que hago o lo que digo. Con el dedo me giras del todo, en cualquier dirección; la
// corona me acerca o me aleja. Tocarme: saludo. Mantener pulsado: ajustes. Mientras llega mi 3D, mi foto quieta.
// (El modo de fotos está guardado en la rama «con-fotos».)
//   Con la muñeca bajada la pantalla se queda negra (apagada) o, si lo eliges, solo con la hora tenue; al
//   girarla para verme, vuelvo (y si hace rato que no te veía, te saludo).
//   El micro de abajo a la derecha: me dictas y lo llevo a tu chat como si me lo hubieras dicho en el PC. Lo
//   que digo allí suena aquí con mi voz mientras me ves (Voz.swift).
import SceneKit
import SwiftUI
import UIKit

struct VistaPrincipal: View {
    @EnvironmentObject var enlace: Enlace
    @Environment(\.isLuminanceReduced) private var atenuada
    @Environment(\.scenePhase) private var fase
    @AppStorage("munecaBajada") private var bajada = "apagada"
    @AppStorage("voltearUV") private var voltearUV = false
    @State private var ajustes = false
    @State private var animador = Animador()
    @State private var avatarAnimado = ""
    @State private var figura: Figura3D?
    // El dedo y la corona.
    @State private var arrastre: CGSize = .zero
    @State private var zoom: Double = 1

    private static let lila = Color(red: 0.78, green: 0.66, blue: 1.0)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if atenuada {
                if bajada == "hora" { horaTenue }
            } else {
                // Yo, en toda la pantalla; encima, transparentes, la hora y la fecha («la hora no debe
                // impedir que se vea por detrás el avatar») y, sobre mis pies, lo que hago o lo que digo.
                contenido
                    .allowsHitTesting(false)
                VStack(spacing: 0) {
                    cabecera
                    Spacer()
                    // (A los dos lados, sitio para el micro: lo de abajo no pasa por debajo de él.)
                    pie.padding(.horizontal, 34).padding(.bottom, 2)
                }
                .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !atenuada {
                TextFieldLink(prompt: Text("Dime…")) {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color(red: 0.45, green: 0.32, blue: 0.85)))
                } onSubmit: { t in
                    Task { await enlace.dictar(t) }
                }
                .buttonStyle(.plain)
                .padding(.trailing, 2)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if let f = figura { animador.tocar(f); f.gesto("sonrisa", durante: 2.2) } }
        .onLongPressGesture { ajustes = true }
        .simultaneousGesture(dedo)
        .focusable(!atenuada)
        .digitalCrownRotation($zoom, from: 0.7, through: 3.0, by: 0.02, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: false)
        .focusEffectDisabled()
        .onChange(of: zoom) { _, z in figura?.ponerZoom(Float(z)) }
        .sheet(isPresented: $ajustes) { VistaAjustesReloj(tris: figura?.tris).environmentObject(enlace) }
        .onChange(of: fase) { _, nueva in if nueva == .active { alVolver() } else { VozReloj.shared.callar() } }
        .onChange(of: atenuada) { antes, ahora in
            if antes && !ahora { alVolver() }
            if ahora { VozReloj.shared.callar() }
        }
        .task(id: claveFigura) { cargarFigura() }
        .task(id: atenuada) {
            // Cada segundo mientras me ves (para ir a la vez que el PC); con la muñeca bajada, cada minuto.
            while !Task.isCancelled {
                // (Con mi voz puesta y viéndome: el PC lo sabe, y calla si no lo estás usando.)
                enlace.oye = !atenuada && fase == .active && VozReloj.shared.activa
                await enlace.actualizar()
                if let v = enlace.visto {
                    if avatarAnimado != v.avatar { avatarAnimado = v.avatar; animador = Animador() }
                    figura?.animador = animador
                    figura?.sigoAlPC = enlace.sigoAlPC
                    if !atenuada, let f = figura {
                        animador.seguir(enlace.estado?.reloj?.mov, recibido: enlace.ultima ?? Date(), rep: f)
                        Medidor.shared.quizaInformar(enlace, avatar: v.avatar, fpsPaquete: 30, modo: "3d", tris: f.tris)
                    }
                }
                try? await Task.sleep(nanoseconds: UInt64((atenuada ? 60 : 1) * 1_000_000_000))
            }
        }
    }

    // MARK: Yo

    @ViewBuilder private var contenido: some View {
        if let fig = figura {
            SceneView(scene: fig.escena, pointOfView: fig.camara, options: [.rendersContinuously], preferredFramesPerSecond: 30, antialiasingMode: .multisampling2X, delegate: fig)
                .ignoresSafeArea()
        } else if let q = enlace.visto?.quieta {
            // (Mientras llega mi 3D: mi foto quieta.)
            Image(uiImage: q)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
        } else {
            Orbe(texto: textoEspera, progreso: progresoEspera)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 30)
        }
    }

    // MARK: El dedo

    private var dedo: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { v in
                let dx = v.translation.width - arrastre.width, dy = v.translation.height - arrastre.height
                arrastre = v.translation
                figura?.arrastrar(dx: Float(dx), dy: Float(dy))
            }
            .onEnded { _ in
                arrastre = .zero
                figura?.soltar()
            }
    }

    // MARK: La muñeca

    private func alVolver() {
        Medidor.shared.reanudar()
        if let f = figura { animador.alVolver(f); f.gesto("sonrisa", durante: 1.8) }
    }

    private var claveFigura: String {
        "\(voltearUV)|\(enlace.visto?.avatar ?? "")|\(enlace.visto?.indice.clave ?? "")|\(enlace.trayendo?.hechos ?? -1)"
    }

    private func cargarFigura() {
        guard let v = enlace.visto else { figura = nil; return }
        if let fig = figura, fig.avatar == v.avatar, fig.indice == v.indice, enlace.trayendo == nil { return }
        guard v.tiene3D, let fig = Figura3D(avatar: v.avatar, indice: v.indice) else { return }
        fig.animador = animador
        fig.sigoAlPC = enlace.sigoAlPC
        fig.ponerZoom(Float(zoom))
        figura = fig
    }

    // MARK: La hora y lo de debajo

    private var cabecera: some View {
        // (Compacta: la hora grande y, a su lado, el día y la fecha; algo transparente y con sombra, para leerse
        // encima de mí sin taparme.)
        TimelineView(.everyMinute) { ctx in
            HStack(alignment: .center, spacing: 6) {
                Text(ctx.date, format: .dateTime.hour().minute())
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(VistaPrincipal.lila)
                VStack(alignment: .leading, spacing: -1) {
                    Text(ctx.date, format: .dateTime.weekday(.wide))
                    Text(ctx.date, format: .dateTime.day().month(.abbreviated))
                }
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.75))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .shadow(color: .black, radius: 3)
            .shadow(color: .black.opacity(0.8), radius: 1)
            .opacity(0.88)
        }
    }

    private var horaTenue: some View {
        TimelineView(.everyMinute) { ctx in
            VStack(spacing: 0) {
                Text(ctx.date, format: .dateTime.hour().minute())
                    .font(.system(size: 52, weight: .medium, design: .rounded))
                    .monospacedDigit()
                Text(ctx.date, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.system(size: 14, weight: .regular, design: .rounded))
            }
            .foregroundStyle(Color.gray)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Debajo: adónde fue lo que me dictaste (unos segundos), lo que digo (mientras lo digo) o lo que hago.
    @ViewBuilder private var pie: some View {
        if let dc = enlace.dictado, Date().timeIntervalSince(dc.cuando) < 6 {
            Text(dc.resultado.map { "Enviado a \($0.a)" } ?? "No he podido enviarlo")
                .font(.footnote)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color(red: 0.25, green: 0.17, blue: 0.5).opacity(0.85), in: Capsule())
        } else if let d = enlace.estado?.reloj?.dice?.texto, !d.isEmpty {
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
    let tris: Int?
    @AppStorage("munecaBajada") private var bajada = "apagada"
    @AppStorage("voltearUV") private var voltearUV = false
    @AppStorage(VozReloj.clave) private var voz = true
    @State private var texto = ""

    var body: some View {
        Form {
            Section("Mi voz") {
                Toggle("Hablarte por el altavoz", isOn: $voz)
                    .onChange(of: voz) { _, v in if !v { VozReloj.shared.callar() } }
                Text("Suena mientras me ves. Para hablarme, el micro de abajo a la derecha.").font(.footnote)
            }
            Section("Con la muñeca bajada") {
                Picker("Pantalla", selection: $bajada) {
                    Text("Apagada").tag("apagada")
                    Text("Solo la hora").tag("hora")
                }
            }
            Section("Para verme al girar la muñeca") {
                Text("En el reloj: Ajustes › General › Volver a la esfera: «Después de 1 hora». Si quieres la pantalla apagada del todo, quita también «Siempre activa» (Pantalla y brillo).")
                    .font(.footnote)
            }
            Section("Dirección de Lilac") {
                TextField("https://…", text: $texto)
                Button("Guardar") { enlace.guardar(texto) }
            }
            Section("Estado") {
                if !enlace.via.isEmpty {
                    Text("Conectada (\(enlace.via))")
                } else {
                    Text("Sin conexión. La dirección se manda desde la app del iPhone.")
                }
                if let v = enlace.visto { Text("Avatar: \(v.avatar)") }
                if tris == nil, enlace.visto != nil { Text("Mi 3D aún no ha llegado: mientras, mi foto quieta.") }
                if let t = enlace.trayendo { Text("Trayendo: \(t.hechos)/\(t.total)") }
                if let tris { Text("3D: \(tris) triángulos") }
                Text(String(format: "Fluidez: %.0f fotogramas/s", Medidor.shared.fps))
            }
            .font(.footnote)
            Section("Pruebas") {
                Toggle("Voltear las texturas del 3D", isOn: $voltearUV)
            }
            .font(.footnote)
        }
        .onAppear { texto = enlace.direccion }
    }
}
