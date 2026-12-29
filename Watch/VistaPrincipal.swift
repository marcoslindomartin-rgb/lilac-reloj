// La pantalla: yo en 3D (el avatar que tengas puesto en el PC, haciendo lo mismo que allí), en toda la pantalla
// (la hora ya la pone watchOS arriba a la derecha; la mía grande sobraba, Marcos 28/12), y debajo lo que hago o lo
// que digo. Con el dedo me giras del todo, en cualquier dirección; la
// corona me acerca o me aleja. Tocarme: saludo. Mantener pulsado: ajustes. Mientras llega mi 3D, mi foto quieta.
// (El modo de fotos está guardado en la rama «con-fotos».)
//   Con la muñeca bajada la pantalla se queda negra (apagada) o, si lo eliges, solo con la hora tenue; al
//   girarla para verme, vuelvo (y si hace rato que no te veía, te saludo).
//   El micro de abajo a la derecha: me dictas y lo llevo a tu chat como si me lo hubieras dicho en el PC. Lo
//   que digo allí suena aquí con mi voz mientras me ves (Voz.swift).
import SceneKit
import SwiftUI
import UIKit
import WatchKit
import WidgetKit
import os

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
    // (28/12/2026) El resumen (botón de abajo a la izquierda), el tamaño de la pantalla (para saber dónde tocas), los
    // fotogramas por segundo según la batería, y lo ya visto (para vibrar solo con lo nuevo).
    @State private var hilos = false
    @ObservedObject private var respuestas = Respuestas.shared
    @FocusState private var focoZoom: Bool
    @State private var teDije: (texto: String, cuando: Date)?
    @State private var tam: CGSize = .zero
    @State private var fps = 30
    @State private var ultimaCara: Double = 0
    @State private var preguntasVistas: Set<String>?
    @State private var tareasVistas: Int?
    @State private var cuandoBateria = Date.distantPast
    @State private var bateria: Float = -1
    @State private var cargando = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if atenuada {
                if bajada == "hora" { horaTenue }
            } else {
                // Yo, en toda la pantalla, y sobre mis pies lo que hago o lo que digo.
                contenido
                    .allowsHitTesting(false)
                VStack(spacing: 0) {
                    Spacer()
                    // (A los dos lados, sitio para el micro: lo de abajo no pasa por debajo de él.)
                    // (Se redibuja cada medio segundo: «Enviado a…» y los subtítulos se quitan a su hora, aunque no llegue
                    // un estado nuevo.)
                    TimelineView(.periodic(from: .now, by: 0.5)) { _ in pie }.padding(.horizontal, 34).padding(.bottom, 2)
                }
                .opacity(hilos ? 0 : 1)
                .allowsHitTesting(false)
                // Arriba, pequeño (Marcos 28/12): el día y la fecha a la izquierda, a la altura de la hora de watchOS, y
                // la batería debajo de esa hora.
                VStack(spacing: 0) {
                    HStack(alignment: .top) {
                        TimelineView(.everyMinute) { ctx in
                            Text(ctx.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                        }
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                        .shadow(color: .black, radius: 2)
                        Spacer()
                    }
                    .padding(.leading, 16)
                    .padding(.top, 10)
                    Spacer()
                }
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
                VStack(spacing: 0) {
                    HStack { Spacer(); bateriaVista }.padding(.trailing, 10)
                    Spacer()
                }
                .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if !atenuada, !hilos {
                // Los hilos (y el resumen del día): me hago pequeña arriba y debajo, los chats. Con cuántas preguntas esperan.
                Button { withAnimation(.easeInOut(duration: 0.3)) { hilos = true } } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color(red: 0.3, green: 0.22, blue: 0.6)))
                        .overlay(alignment: .topTrailing) {
                            let luego = respuestas.luego
                            let n = (enlace.estado?.reloj?.preguntas ?? []).filter { !luego.contains($0.id) }.count
                            if n > 0 { Text("\(n)").font(.system(size: 10, weight: .bold)).padding(3).background(Circle().fill(.orange)) }
                        }
                }
                .buttonStyle(.plain)
                .padding(.leading, 2)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !atenuada, !hilos {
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
        .background(GeometryReader { g in Color.clear.onAppear { tam = g.size }.onChange(of: g.size) { _, s in tam = s; figura?.tamVista = s } })
        // Tocarme: en la cara, me sorprendo, sonrío y te miro; en el resto, saludo.
        .onTapGesture { p in
            guard let f = figura else { return }
            // (Un toque corto en la muñeca: te he notado.)
            WKInterfaceDevice.current().play(.click)
            if tam.width > 0, f.tocado(p.x / tam.width, p.y / tam.height) { return }
            animador.tocar(f); f.gesto("sonrisa", durante: 2.2)
        }
        .onLongPressGesture { ajustes = true }
        .simultaneousGesture(dedo)
        // (Con los hilos abiertos, la corona pasa la lista; si no, me acerca o me aleja.)
        .focusable(!atenuada && !hilos)
        .focused($focoZoom)
        .digitalCrownRotation($zoom, from: 0.7, through: 3.0, by: 0.02, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: false)
        .focusEffectDisabled()
        .onChange(of: zoom) { _, z in figura?.ponerZoom(Float(z)) }
        // (28/12/2026, Marcos: «no quiero perderte de la pantalla».) Encima de mí, translúcidos y sin taparme: los hilos
        // (yo, pequeña, arriba) o mi pregunta, sobre mis pies. Van fuera de los gestos de girarme: al pasar la lista con
        // el dedo no me giro.
        .overlay(alignment: .bottom) {
            if !atenuada, hilos {
                PanelHilos(figura: figura) { withAnimation(.easeInOut(duration: 0.3)) { hilos = false } }
                    .environmentObject(enlace)
                    .frame(height: max(120, tam.height * 0.6))
                    .contentShape(Rectangle())
                    .onTapGesture {}
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .ignoresSafeArea(edges: .bottom)
            } else if !atenuada, let p = preguntaVisible {
                TarjetaPregunta(pregunta: p, figura: figura)
                    .environmentObject(enlace)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 38)
                    .contentShape(Rectangle())
                    .onTapGesture {}
                    .transition(.opacity)
            }
        }
        .onChange(of: hilos) { _, h in
            figura?.pequena = h
            if !h { focoZoom = true }
            CajaNegra.shared.apunta(h ? "hilos abiertos" : "hilos cerrados")
        }
        .sheet(isPresented: $ajustes) { VistaAjustesReloj(tris: figura?.tris).environmentObject(enlace) }
        // (Al bajar la muñeca sigo hablando hasta acabar; si me tapas con la mano, me callo. Fuera de la app, me callo.)
        .onChange(of: fase) { _, nueva in
            CajaNegra.shared.apunta(nueva == .active ? "activa" : nueva == .background ? "fondo" : "inactiva")
            if nueva == .active {
                alVolver()
            } else if nueva == .background {
                VozReloj.shared.callar(); Muneca.shared.apagar()
            } else if nueva == .inactive, !atenuada {
                // (Sin «Siempre activa», bajar la muñeca deja la app inactiva sin atenuar: lo mismo que al atenuar.)
                if Muneca.shared.tapada() { VozReloj.shared.callar() }
                Muneca.shared.apagar()
                hilos = false
            }
        }
        .onChange(of: atenuada) { antes, ahora in
            CajaNegra.shared.apunta(ahora ? "muñeca bajada" : "muñeca arriba")
            if ahora { hilos = false }
            if antes && !ahora { alVolver() }
            if ahora {
                if Muneca.shared.tapada() { VozReloj.shared.callar() }
                Muneca.shared.apagar()
            }
        }
        .onAppear {
            CajaNegra.shared.apunta("vista: aparece")
            Muneca.shared.encender(); _ = Medidor.shared
            focoZoom = true
            if UserDefaults.standard.bool(forKey: "pruebaHilos") { hilos = true }
        }
        .task(id: claveFigura) { cargarFigura() }
        .task(id: visible) {
            // Cada segundo mientras me ves (para ir a la vez que el PC); con la muñeca bajada, cada minuto.
            var vuelta = 0
            while !Task.isCancelled {
                vuelta += 1
                if vuelta <= 60, vuelta % 10 == 0 { CajaNegra.shared.apunta("latido \(vuelta)") }
                // (Con mi voz puesta y viéndome: el PC lo sabe, y calla si no lo estás usando.)
                // (29/12/2026, Marcos: «debería poder sonar el reloj aunque no esté activa la pantalla».) Con mi voz activa y la
                // app abierta (también con la muñeca bajada), te escucho: Lilac me prepara la voz y la digo aquí.
                enlace.oye = fase != .background && VozReloj.shared.activa
                VozReloj.shared.pantallaVisible = visible
                await enlace.actualizar()
                novedades()
                if let v = enlace.visto {
                    if avatarAnimado != v.avatar { avatarAnimado = v.avatar; animador = Animador() }
                    figura?.animador = animador
                    figura?.sigoAlPC = enlace.sigoAlPC
                    if visible, let f = figura {
                        // (El movimiento del PC solo si es de ahora: uno viejo hacía repetir el gesto cada segundo.)
                        animador.seguir(enlace.sigoAlPC ? enlace.estado?.reloj?.mov : nil, recibido: enlace.ultima ?? Date(), rep: f)
                        Medidor.shared.quizaInformar(enlace, avatar: v.avatar, fpsPaquete: 30, modo: "3d", tris: f.tris)
                    }
                }
                // (Sin el PC ni el iPhone, cada 5 s: no se amontonan los intentos ni se gasta batería en balde.)
                // (29/12/2026: en UInt64 desde el principio. En el Ultra 1 Int es de 32 bits y 5 × 1.000.000.000 no cabe: la app se cerraba al no
                // tener conexión o con la muñeca bajada; lo dijo el informe del iPhone.)
                // (Con la muñeca bajada y mi voz activa, cada 10 s: para no perder lo que digo; sin voz, cada minuto.)
                let espera: UInt64 = !visible ? (enlace.oye ? 10 : 60) : enlace.sinNadie ? 5 : 1
                try? await Task.sleep(nanoseconds: espera * 1_000_000_000)
            }
        }
    }

    // MARK: Yo

    @ViewBuilder private var contenido: some View {
        if let fig = figura {
            SceneView(scene: fig.escena, pointOfView: fig.camara, options: [.rendersContinuously], preferredFramesPerSecond: fps, antialiasingMode: fps < 30 ? .none : .multisampling2X, delegate: fig)
                .id(ObjectIdentifier(fig))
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
        Muneca.shared.encender()
        // (Lo que te dije con la pantalla apagada: unos segundos debajo, al levantar la muñeca.)
        if let t = VozReloj.shared.loQueTeDije() { teDije = (t, Date()) }
        if let f = figura { animador.alVolver(f); f.gesto("sonrisa", durante: 1.8) }
        // El saludo de la mañana: la primera vez que me miras cada día, desde las 6 (lo dice Lilac con mi voz).
        let d = Calendar.current.dateComponents([.year, .month, .day, .hour], from: Date())
        let hoy = "\(d.year ?? 0)-\(d.month ?? 0)-\(d.day ?? 0)"
        if (d.hour ?? 0) >= 6, UserDefaults.standard.string(forKey: "saludoDia") != hoy, VozReloj.shared.activa {
            // (Se apunta solo si llegó: sin conexión, lo intento otra vez al volver a mirarme.)
            Task { if await enlace.saludo() { UserDefaults.standard.set(hoy, forKey: "saludoDia") } }
        }
    }

    /// Lo nuevo de cada estado: la cara que pongo por lo que pasa en el PC, si pienso, una vibración si hay una
    /// pregunta mía nueva (o termino algo), mi estado para el widget, y menos fotogramas con poca batería.
    private func novedades() {
        let r = enlace.estado?.reloj
        // (La cara y el «pensando», solo con un estado de ahora; con uno viejo me quedaba con la duda puesta.)
        let ahora = enlace.sigoAlPC ? r : nil
        if let c = ahora?.cara, c.id != ultimaCara { ultimaCara = c.id; figura?.caraDelPC(c.nombre) }
        figura?.pensando = ahora?.pensando ?? false
        if let ps = r?.preguntas {
            let ids = Set(ps.map { $0.id })
            if let antes = preguntasVistas, !ids.subtracting(antes).isEmpty, !atenuada {
                WKInterfaceDevice.current().play(.notification)
                // (Miro a la tarjeta de la pregunta, abajo.)
                figura?.mirarA(0.5, 0.85, durante: 3)
            }
            preguntasVistas = ids
        }
        if let t = r?.resumen?.tareas {
            if let antes = tareasVistas, t > antes, !atenuada { WKInterfaceDevice.current().play(.success) }
            tareasVistas = t
        }
        // (La complicación: lo que hago y mis preguntas, en el grupo de apps; ver Esfera.)
        Esfera.actualizar(enlace.estado)
        // (Batería: con poca, menos fotogramas; cargando, los de siempre. Se mira cada minuto.)
        if Date().timeIntervalSince(cuandoBateria) > 60 {
            cuandoBateria = Date()
            let dev = WKInterfaceDevice.current()
            dev.isBatteryMonitoringEnabled = true
            let l = dev.batteryLevel, carga = dev.batteryState == .charging || dev.batteryState == .full
            let nuevo = carga || l < 0 ? 30 : l < 0.1 ? 15 : l < 0.2 ? 20 : 30
            bateria = l; cargando = carga
            if nuevo != fps { fps = nuevo }
            if !atenuada { CajaNegra.shared.apunta(String(format: "memoria libre %d MB, %.0f fps, batería %.0f %%", os_proc_available_memory() / 1_048_576, Medidor.shared.fps, max(0, l) * 100)) }
        }
    }

    /// Mi pregunta de ahora, para la tarjeta: la primera que no hayas dejado para luego (con el PC a la vista).
    private var preguntaVisible: EstadoLilac.Pregunta? {
        // («pruebaPregunta»: una de ejemplo, para las capturas del simulador, que no tiene PC.)
        if UserDefaults.standard.bool(forKey: "pruebaPregunta") {
            return EstadoLilac.Pregunta(sid: "prueba", chat: "Visor IRM", tipo: "pregunta", texto: "¿Subo los cambios del perfil 7 al repositorio?", at: 1, responder: true)
        }
        guard enlace.estado != nil else { return nil }
        let luego = respuestas.luego
        return (enlace.estado?.reloj?.preguntas ?? []).first { !luego.contains($0.id) }
    }

    private var claveFigura: String {
        // (Sin cuántos archivos han llegado: con cada uno se rehacía el 3D entero, con dos modelos en memoria a la vez.)
        "\(voltearUV)|\(enlace.visto?.avatar ?? "")|\(enlace.visto?.indice.clave ?? "")|\(enlace.visto?.tiene3D ?? false)"
    }

    /// ¿Me estás viendo? (Muñeca arriba y la app delante.)
    private var visible: Bool { !atenuada && fase == .active }

    private func cargarFigura() {
        guard let v = enlace.visto else { figura = nil; return }
        if let fig = figura, fig.avatar == v.avatar, fig.indice == v.indice { return }
        // (Otro avatar: fuera el 3D del anterior ya, antes de cargar el nuevo; mientras, la foto quieta.)
        // (29/12/2026, Marcos: «se cierra al cambiar de avatar; antes era más fluido».) Como en la 0.7.2: el 3D de antes
        // se suelta y el nuevo se carga en el mismo paso, sin esperas; el viejo sigue vivo hasta el final de esta función
        // (el motor 3D puede estar dibujando un fotograma suyo). Soltarlo y esperar, o soltarlo en segundo plano, cerraba
        // la app.
        let anterior = figura
        if anterior != nil { figura = nil }
        defer { _ = anterior }
        if v.tiene3D { CajaNegra.shared.apunta("figura de \(v.avatar): cargo") }
        guard v.tiene3D, let fig = Figura3D(avatar: v.avatar, indice: v.indice) else {
            if v.tiene3D { CajaNegra.shared.apunta("figura de \(v.avatar): no se pudo cargar") }
            return
        }
        CajaNegra.shared.apunta("figura de \(v.avatar): \(fig.tris) triángulos, memoria libre \(os_proc_available_memory() / 1_048_576) MB")
        fig.tamVista = tam
        fig.animador = animador
        fig.sigoAlPC = enlace.sigoAlPC
        fig.ponerZoom(Float(zoom))
        fig.pequena = hilos
        figura = fig
    }

    // MARK: La hora y lo de debajo

    /// La batería del reloj, con su icono (naranja por debajo del 20 %; con un rayo si carga). Se mira cada minuto.
    @ViewBuilder private var bateriaVista: some View {
        if bateria >= 0 {
            HStack(spacing: 3) {
                Image(systemName: cargando ? "battery.100percent.bolt" : bateria < 0.2 ? "battery.25percent" : bateria < 0.5 ? "battery.50percent" : bateria < 0.8 ? "battery.75percent" : "battery.100percent")
                Text("\(Int((bateria * 100).rounded())) %")
            }
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundStyle(bateria < 0.2 && !cargando ? Color.orange : Color.white.opacity(0.8))
            .shadow(color: .black, radius: 2)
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
        if preguntaVisible != nil, !(VozReloj.shared.habla().sonando) {
            // (Con la tarjeta de la pregunta, debajo no va nada más, salvo los subtítulos si hablo.)
            EmptyView()
        } else if let dc = enlace.dictado, Date().timeIntervalSince(dc.cuando) < 6 {
            Text(dc.resultado?.a.map { "Enviado a \($0)" } ?? (dc.resultado?.error == "chat" ? "No encuentro ese chat" : "No he podido enviarlo"))
                .font(.footnote)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color(red: 0.25, green: 0.17, blue: 0.5).opacity(0.85), in: Capsule())
        } else if let td = teDije, Date().timeIntervalSince(td.cuando) < 8, !(VozReloj.shared.habla().sonando) {
            // (Lo que te dije con la pantalla apagada.)
            Text("Te dije: " + td.texto)
                .font(.footnote)
                .lineLimit(3)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(red: 0.25, green: 0.17, blue: 0.5).opacity(0.85), in: RoundedRectangle(cornerRadius: 10))
        } else if let d = subtitulo, !d.isEmpty {
            // (Los subtítulos: la frase que suena aquí; si no, la que digo en el PC, solo si el estado es de ahora mismo.)
            Text(d)
                .font(.footnote)
                .lineLimit(3)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
        } else if enlace.estado == nil, figura != nil {
            // (Sin el PC sigo aquí con lo último que traje: solo un aviso pequeño.)
            Label("Sin PC", systemImage: "wifi.slash")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.55))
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

    /// Lo que digo: la frase que suena en el reloj o, si no suena nada aquí, la que digo en el PC, pero solo con un
    /// estado de hace menos de 3 s (si el reloj deja de recibirlo, no se queda pegada la última frase).
    private var subtitulo: String? {
        let h = VozReloj.shared.habla()
        if h.sonando, let t = h.texto, !t.isEmpty { return t }
        guard let u = enlace.ultima, Date().timeIntervalSince(u) < 3 else { return nil }
        return enlace.estado?.reloj?.dice?.texto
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
