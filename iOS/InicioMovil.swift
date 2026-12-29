// La pestaña Inicio del iPhone (29/12/2026, diseño A elegido por Marcos: «la propia app hay que modernizarla»):
//   · arriba, lo más grande, yo en 3D en vivo (TarjetaYo, la misma capa que sale a la ventana flotante) con la píldora
//     de lo que hago;
//   · tres botones: «Flotante» (abre o cierra la ventana flotante), «Háblame» (escribes o dictas y lo llevo yo adonde
//     toque: Lilac.dictar sin chat) y «Avatar» (la cuadrícula de mis avatares: Lilac.avatares, su miniatura y
//     Lilac.ponerAvatar);
//   · mi pregunta, si la hay, en ámbar (Sí / No / micro / Luego);
//   · «Mis chats»: los cinco primeros; al tocar uno, se abre en la pestaña Hilos.
import SwiftUI
import UIKit

struct VistaInicio: View {
    @Binding var pestana: Pestana
    @ObservedObject private var vigia = VigiaMovil.shared
    @ObservedObject private var flotante = Flotante.shared
    @ObservedObject private var actividad = ActividadMovil.shared
    @ObservedObject private var respuestas = RespuestasMovil.shared
    @ObservedObject private var hilos = AlmacenHilos.shared
    // (Pruebas del simulador: las hojas abiertas solas, para las capturas.)
    @State private var hablar = UserDefaults.standard.bool(forKey: "pruebaHablarme")
    @State private var avatares = UserDefaults.standard.bool(forKey: "pruebaAvatares")

    init(pestana: Binding<Pestana>) { _pestana = pestana }

    private var dir: String { UserDefaults.standard.string(forKey: Lilac.claveDireccion) ?? "" }

    private var preguntas: [EstadoLilac.Pregunta] {
        (vigia.estado?.reloj?.preguntas ?? []).filter { !respuestas.luego.contains($0.id) }.sorted { $0.at > $1.at }
    }

    var body: some View {
        GeometryReader { g in
            ScrollViewReader { sv in
                ScrollView {
                    VStack(spacing: 18) {
                        cabecera
                        TarjetaYo()
                            .frame(height: min(460, max(280, g.size.height * 0.47)))
                        botones
                        avisos
                        if dir.isEmpty { bienvenida }
                        pregunta
                        chats.id("chats")
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 28)
                    .animation(Tema.muelle, value: preguntas.map(\.id))
                }
                .scrollIndicators(.hidden)
                .refreshable {
                    await vigia.pedirYa()
                    await hilos.cargar()
                }
                .onAppear {
                    // (Pruebas del simulador: bajar hasta «Mis chats», para la captura.)
                    if UserDefaults.standard.bool(forKey: "pruebaInicioAbajo") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { withAnimation { sv.scrollTo("chats", anchor: .bottom) } }
                    }
                }
            }
        }
        .background(Tema.fondo.ignoresSafeArea())
        .task {
            while !Task.isCancelled {
                await hilos.cargar()
                try? await Task.sleep(nanoseconds: 8_000_000_000)
            }
        }
        .sheet(isPresented: $hablar) {
            HojaHablarme()
                .presentationDetents([.height(330), .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Tema.fondo)
                .presentationCornerRadius(32)
        }
        .sheet(isPresented: $avatares) {
            HojaAvatares()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Tema.fondo)
                .presentationCornerRadius(32)
        }
    }

    // MARK: Las partes

    private var saludo: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 6 ? "Buenas noches" : h < 13 ? "Buenos días" : h < 21 ? "Buenas tardes" : "Buenas noches"
    }

    private var cabecera: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                Text(saludo)
                    .font(Tema.letra(.subheadline, .medium))
                    .foregroundStyle(Tema.secundario)
                Text("Lilac")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(Tema.texto)
            }
            Spacer(minLength: 8)
            if let r = vigia.estado?.reloj?.resumen {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(Tema.verdeClaro)
                    Text(resumenCorto(r))
                        .foregroundStyle(Tema.texto)
                        .contentTransition(.numericText())
                }
                .font(Tema.letra(.footnote, .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Capsule().fill(Tema.tarjeta2))
                .overlay(Capsule().strokeBorder(Tema.borde, lineWidth: 1))
                .padding(.bottom, 4)
            }
        }
    }

    private func resumenCorto(_ r: EstadoLilac.Resumen) -> String {
        let m = r.minutos ?? 0
        let t = "\(r.tareas) \(r.tareas == 1 ? "tarea" : "tareas")"
        return m <= 0 ? t : m >= 60 ? "\(t) · \(m / 60) h \(m % 60) min" : "\(t) · \(m) min"
    }

    private var botones: some View {
        HStack(spacing: 12) {
            BotonGrande(titulo: flotante.activa ? "Quitar" : "Flotante", icono: flotante.activa ? "pip.exit" : "pip.enter", principal: true) {
                flotante.alternar()
            }
            BotonGrande(titulo: "Háblame", icono: "mic.fill") { hablar = true }
            BotonGrande(titulo: "Avatar", icono: "person.crop.circle.fill") { avatares = true }
        }
    }

    /// Lo que la ventana flotante o la isla tienen que contarte (que no puede flotar aún, que la isla no ha empezado…).
    @ViewBuilder
    private var avisos: some View {
        let ts = [flotante.aviso, actividad.aviso].filter { !$0.isEmpty }
        if !ts.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(ts, id: \.self) { t in
                    Label(t, systemImage: "info.circle.fill")
                        .font(Tema.letra(.footnote))
                        .foregroundStyle(Tema.secundario)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .transition(.opacity)
        }
    }

    private var bienvenida: some View {
        EstadoVacio(icono: "link", titulo: "Conéctame con tu PC",
                    texto: "Pon la dirección de Lilac (la de Tailscale, con su puerto) y aquí verás lo que hago, mis preguntas y mis chats.",
                    boton: "Poner la dirección") { pestana = .reloj }
            .tarjeta()
    }

    @ViewBuilder
    private var pregunta: some View {
        if let p = preguntas.first {
            VStack(spacing: 8) {
                TarjetaPreguntaMovil(pregunta: p)
                    .id(p.id)
                    .transition(.asymmetric(insertion: .scale(scale: 0.96).combined(with: .opacity), removal: .opacity))
                if preguntas.count > 1 {
                    Button { pestana = .hilos } label: {
                        HStack(spacing: 4) {
                            Text(preguntas.count == 2 ? "Tengo otra pregunta" : "Tengo \(preguntas.count - 1) preguntas más")
                            Image(systemName: "chevron.right")
                        }
                        .font(Tema.letra(.footnote, .semibold))
                        .foregroundStyle(Tema.ambarTitulo)
                    }
                    .buttonStyle(EstiloPulsar())
                }
            }
        }
    }

    private var chats: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Mis chats")
                    .font(Tema.letra(.title3, .bold))
                    .foregroundStyle(Tema.texto)
                Spacer()
                if !hilos.lista.isEmpty {
                    Button { PeticionHilo.shared.sid = ""; pestana = .hilos } label: {
                        HStack(spacing: 3) {
                            Text("Ver todos")
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                        }
                        .font(Tema.letra(.subheadline, .semibold))
                        .foregroundStyle(Tema.lilaClaro)
                    }
                    .buttonStyle(EstiloPulsar())
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 6)
            if hilos.lista.isEmpty {
                if hilos.cargando, !dir.isEmpty {
                    ProgressView().tint(Tema.lilaClaro).frame(maxWidth: .infinity).padding(.vertical, 30)
                } else if hilos.sinConexion {
                    EstadoVacio(icono: "wifi.slash", titulo: "Sin conexión con el PC",
                                texto: dir.isEmpty ? "Aún no sé dónde está Lilac." : "Cuando el PC responda, aquí salen mis chats.")
                } else {
                    EstadoVacio(icono: "bubble.left.and.bubble.right", titulo: "No hay chats de estos días",
                                texto: "Cuando trabaje en algo, lo verás aquí.")
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(hilos.ordenada.prefix(5).enumerated()), id: \.element.id) { i, h in
                        if i > 0 { Rectangle().fill(Tema.borde).frame(height: 1).padding(.leading, 64) }
                        Button {
                            pestana = .hilos
                            PeticionHilo.shared.sid = h.id
                        } label: {
                            FilaHilo(hilo: h, compacta: true)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 11)
                        }
                        .buttonStyle(EstiloFila())
                    }
                }
                .padding(.bottom, 6)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .tarjeta(radio: 24)
    }
}

// MARK: Háblame

/// Escribes o dictas (con el micro del teclado) y lo llevo yo al chat que toque (Lilac.dictar sin chat).
struct HojaHablarme: View {
    @Environment(\.dismiss) private var cerrar
    @State private var texto = ""
    @State private var enviando = false
    @State private var resultado: (texto: String, ok: Bool)?
    @State private var enviados = 0
    @FocusState private var foco: Bool

    private var vacio: Bool { texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Háblame")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(Tema.texto)
                    Text("Lo llevo yo al chat que toque.")
                        .font(Tema.letra(.subheadline))
                        .foregroundStyle(Tema.secundario)
                }
                Spacer()
                Button { cerrar() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Tema.secundario)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Tema.tarjeta2))
                }
                .buttonStyle(EstiloPulsar())
                .accessibilityLabel("Cerrar")
            }
            HStack(alignment: .bottom, spacing: 10) {
                TextField("", text: $texto, prompt: Text("Escríbeme o díctame…").foregroundStyle(Tema.secundario), axis: .vertical)
                    .lineLimit(2...6)
                    .focused($foco)
                    .font(Tema.letra(.body))
                    .foregroundStyle(Tema.texto)
                    .padding(16)
                    .tarjeta(Tema.tarjeta2, radio: 22)
                Button { enviar() } label: {
                    Image(systemName: enviando ? "hourglass" : "arrow.up")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(vacio ? Tema.secundario : Color.white)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 50, height: 50)
                        .background(Circle().fill(vacio ? Tema.tarjeta2 : Tema.lila))
                        .shadow(color: vacio ? .clear : Tema.lila.opacity(0.4), radius: 10, y: 4)
                }
                .buttonStyle(EstiloPulsar())
                .disabled(vacio || enviando)
                .accessibilityLabel("Enviar")
            }
            if let r = resultado {
                Label(r.texto, systemImage: r.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(Tema.letra(.subheadline, .semibold))
                    .foregroundStyle(r.ok ? Tema.verdeClaro : Tema.ambarTitulo)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                Label("Con el micro del teclado me lo puedes dictar.", systemImage: "mic.fill")
                    .font(Tema.letra(.footnote))
                    .foregroundStyle(Tema.secundario)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 26)
        .animation(Tema.muelle, value: resultado?.texto)
        .sensoryFeedback(.success, trigger: enviados)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { foco = true } }
    }

    private func enviar() {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !enviando else { return }
        let d = UserDefaults.standard.string(forKey: Lilac.claveDireccion) ?? ""
        guard !d.isEmpty else { resultado = ("Antes, pon la dirección de Lilac en Reloj.", false); return }
        enviando = true
        resultado = nil
        Task { @MainActor in
            let r = await Lilac.dictar(d, t, id: UUID().uuidString)
            enviando = false
            if let a = r?.a {
                texto = ""
                enviados += 1
                resultado = ("Enviado a \(a)", true)
                try? await Task.sleep(nanoseconds: 1_300_000_000)
                cerrar()
                AvisosApp.shared.mostrar("Enviado a \(a)", icono: "paperplane.fill")
            } else {
                resultado = ("No he podido enviarlo: ¿está el PC encendido?", false)
            }
        }
    }
}

// MARK: Mis avatares

/// La cuadrícula de mis avatares, con su miniatura y su nombre; el que llevo, marcado. Al tocar otro, me lo pongo.
struct HojaAvatares: View {
    @Environment(\.dismiss) private var cerrar
    @State private var lista: [AvatarLilac]?
    @State private var fallo = false
    @State private var cambiando: String?
    @State private var error: String?
    @State private var cambios = 0

    private var dir: String { UserDefaults.standard.string(forKey: Lilac.claveDireccion) ?? "" }
    private let columnas = [GridItem(.adaptive(minimum: 98, maximum: 140), spacing: 14)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Mis avatares")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(Tema.texto)
                    Text("Con cuál me ves en el PC, en el reloj y aquí.")
                        .font(Tema.letra(.subheadline))
                        .foregroundStyle(Tema.secundario)
                }
                Spacer()
                Button { cerrar() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Tema.secundario)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Tema.tarjeta2))
                }
                .buttonStyle(EstiloPulsar())
                .accessibilityLabel("Cerrar")
            }
            .padding(.horizontal, 20)
            .padding(.top, 26)
            .padding(.bottom, 14)
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(Tema.letra(.footnote, .semibold))
                    .foregroundStyle(Tema.ambarTitulo)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
                    .transition(.opacity)
            }
            ScrollView {
                if let lista, !lista.isEmpty {
                    LazyVGrid(columns: columnas, spacing: 18) {
                        ForEach(lista) { a in celda(a) }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 30)
                } else if fallo || lista != nil {
                    EstadoVacio(icono: "wifi.slash", titulo: lista == nil ? "No encuentro mis avatares" : "Aún no tengo avatares",
                                texto: lista == nil ? "Sin conexión con el PC." : nil,
                                boton: "Reintentar") { Task { await cargar() } }
                } else {
                    VStack(spacing: 12) {
                        ProgressView().tint(Tema.lilaClaro)
                        Text("Mirando mis avatares…").font(Tema.letra(.subheadline)).foregroundStyle(Tema.secundario)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 50)
                }
            }
            .scrollIndicators(.hidden)
        }
        .animation(Tema.muelle, value: error)
        .sensoryFeedback(.selection, trigger: cambios)
        .task { await cargar() }
    }

    private func celda(_ a: AvatarLilac) -> some View {
        let actual = a.actual == true
        let forma = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return Button { elegir(a) } label: {
            VStack(spacing: 8) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .background(forma.fill(LinearGradient(colors: [Tema.tarjeta2, Tema.tarjeta], startPoint: .top, endPoint: .bottom)))
                    .overlay {
                        AsyncImage(url: Lilac.miniatura(dir, a.id), transaction: Transaction(animation: .easeOut(duration: 0.25))) { fase in
                            switch fase {
                            case .success(let img):
                                img.resizable().scaledToFit().padding(6).transition(.opacity)
                            case .failure:
                                Image(systemName: a.cuerpo == true ? "figure.stand" : "person.crop.circle")
                                    .font(.system(size: 30, weight: .medium))
                                    .foregroundStyle(Tema.secundario)
                            default:
                                ProgressView().tint(Tema.lilaClaro)
                            }
                        }
                    }
                    .overlay {
                        if cambiando == a.id {
                            ZStack {
                                Color.black.opacity(0.45)
                                ProgressView().tint(.white)
                            }
                        }
                    }
                    .clipShape(forma)
                    .overlay(forma.strokeBorder(actual ? Tema.lila : Tema.borde, lineWidth: actual ? 2.5 : 1))
                    .overlay(alignment: .topTrailing) {
                        if actual {
                            Image(systemName: "checkmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Tema.lila)
                                .font(.system(size: 22))
                                .padding(6)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .shadow(color: actual ? Tema.lila.opacity(0.35) : .clear, radius: 12, y: 4)
                Text(a.nombre)
                    .font(Tema.letra(.footnote, actual ? .semibold : .medium))
                    .foregroundStyle(actual ? Tema.lilaClaro : Tema.texto)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(EstiloPulsar())
        .disabled(cambiando != nil)
        .accessibilityLabel(actual ? "\(a.nombre), el que llevo" : a.nombre)
    }

    private func cargar() async {
        let d = dir
        guard !d.isEmpty else { fallo = true; return }
        if let l = await Lilac.avatares(d) {
            withAnimation(Tema.muelle) { lista = l }
            fallo = false
        } else if lista == nil {
            fallo = true
        }
    }

    private func elegir(_ a: AvatarLilac) {
        guard cambiando == nil else { return }
        if a.actual == true {
            cerrar()
            AvisosApp.shared.mostrar("Ya me ves como «\(a.nombre)»", icono: "sparkles", color: Tema.lilaClaro)
            return
        }
        cambiando = a.id
        error = nil
        cambios += 1
        let d = dir
        Task { @MainActor in
            let ok = await Lilac.ponerAvatar(d, a.id)
            cambiando = nil
            if ok {
                await cargar()
                try? await Task.sleep(nanoseconds: 500_000_000)
                cerrar()
                AvisosApp.shared.mostrar("Me pongo «\(a.nombre)»: llego en un momento", icono: "sparkles", color: Tema.lilaClaro, segundos: 4)
            } else {
                error = "No he podido cambiarme: ¿está el PC encendido?"
            }
        }
    }
}
