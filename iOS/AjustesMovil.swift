// La pestaña Reloj del iPhone (29/12/2026, diseño nuevo): lo que antes era el formulario gris de «Dirección y reloj».
//   · Conexión con Lilac: la dirección (la de Tailscale, con su puerto), probarla y guardarla y pasarla al reloj;
//   · tu Apple Watch: si está emparejado, si tiene la app y si está al alcance (lo que dice WatchConnectivity), cómo va
//     el paquete de mi avatar y pasarlo ahora;
//   · este iPhone: si salgo flotando al salir de la app y si quieres la isla dinámica;
//   · detalles (cómo voy en la ventana flotante, lo grabado, el paquete del iPhone) y la versión.
// (El relevo con el reloj es el de siempre: EnlaceTelefono, en LilacTelefonoApp.swift; aquí solo se lee.)
import SwiftUI
import WatchConnectivity

struct VistaRelojMovil: View {
    @EnvironmentObject var enlace: EnlaceTelefono
    @ObservedObject private var flotante = Flotante.shared
    @ObservedObject private var vigia = VigiaMovil.shared
    @ObservedObject private var actividad = ActividadMovil.shared
    @AppStorage(Flotante.claveAuto) private var auto = true
    @AppStorage(ActividadMovil.clave) private var isla = true
    @State private var reloj = EstadoRelojWC()
    @State private var probando = false
    @State private var pasando = false
    @FocusState private var foco: Bool

    private static let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "?"

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                CabeceraPestana(titulo: "Reloj", subtitulo: reloj.resumen) { MiniYo() }
                    .padding(.top, 8)
                conexion
                apple
                iphone
                detalles
                Text("Lilac \(VistaRelojMovil.version)")
                    .font(Tema.letra(.caption))
                    .foregroundStyle(Tema.secundario.opacity(0.7))
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .background(Tema.fondo.ignoresSafeArea())
        .task {
            // (Cómo está el reloj, cada pocos segundos mientras se ve.)
            while !Task.isCancelled {
                let r = EstadoRelojWC.leer()
                if r != reloj { withAnimation(Tema.muelle) { reloj = r } }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    // MARK: Conexión con Lilac

    private var respondeBien: Bool { enlace.aviso.hasPrefix("Lilac responde") || enlace.aviso.hasPrefix("Enviada") }

    private var conexion: some View {
        VStack(alignment: .leading, spacing: 10) {
            TituloApartado(texto: "Conexión con Lilac", icono: "link")
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "network")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Tema.lilaClaro)
                    TextField("", text: $enlace.direccion, prompt: Text("https://…").foregroundStyle(Tema.secundario))
                        .focused($foco)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .font(Tema.letra(.body))
                        .foregroundStyle(Tema.texto)
                }
                .padding(.horizontal, 14)
                .frame(height: 50)
                .tarjeta(Tema.tarjeta2, radio: 16)
                Text("La misma con la que abres Lilac en el móvil (la de Tailscale, con su puerto).")
                    .font(Tema.letra(.footnote))
                    .foregroundStyle(Tema.secundario)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button {
                        foco = false
                        probando = true
                        Task { await enlace.probar(); probando = false }
                    } label: {
                        Label(probando ? "Probando…" : "Probar", systemImage: "antenna.radiowaves.left.and.right")
                            .font(Tema.letra(.subheadline, .semibold))
                            .foregroundStyle(Tema.lilaClaro)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(Capsule().fill(Tema.lila.opacity(0.16)))
                    }
                    Button {
                        foco = false
                        enlace.enviar()
                    } label: {
                        Label("Guardar y enviar", systemImage: "paperplane.fill")
                            .font(Tema.letra(.subheadline, .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(Capsule().fill(Tema.lila))
                    }
                }
                .buttonStyle(EstiloPulsar())
                .disabled(enlace.direccion.trimmingCharacters(in: .whitespaces).isEmpty)
                if !enlace.aviso.isEmpty {
                    Label(enlace.aviso, systemImage: respondeBien ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(Tema.letra(.footnote, .medium))
                        .foregroundStyle(respondeBien ? Tema.verdeClaro : Tema.ambarTitulo)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
            }
            .padding(16)
            .tarjeta()
            .animation(Tema.muelle, value: enlace.aviso)
        }
    }

    // MARK: El reloj

    private var apple: some View {
        VStack(alignment: .leading, spacing: 10) {
            TituloApartado(texto: "Tu Apple Watch", icono: "applewatch")
            VStack(spacing: 0) {
                FilaEstadoReloj(texto: "Emparejado con este iPhone", icono: "applewatch", ok: reloj.emparejado)
                separador
                FilaEstadoReloj(texto: "Con la app de Lilac", icono: "app.badge.checkmark", ok: reloj.instalada)
                separador
                FilaEstadoReloj(texto: "Al alcance ahora", icono: "dot.radiowaves.left.and.right", ok: reloj.alcance,
                                nota: reloj.alcance ? nil : "Con la app abierta en el reloj")
                separador
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "shippingbox.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Tema.lilaClaro)
                            .frame(width: 30, height: 30)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Tema.lila.opacity(0.16)))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Mi avatar en el reloj")
                                .font(Tema.letra(.body, .semibold))
                                .foregroundStyle(Tema.texto)
                            Text(enlace.paquete.isEmpty ? "Aún no sé cómo va: toca «Pasarlo ahora»." : enlace.paquete)
                                .font(Tema.letra(.footnote))
                                .foregroundStyle(Tema.secundario)
                                .fixedSize(horizontal: false, vertical: true)
                            if enlace.enviando > 0 {
                                Label("Pasando al reloj: \(enlace.enviando) \(enlace.enviando == 1 ? "archivo" : "archivos") por enviar", systemImage: "arrow.triangle.2.circlepath")
                                    .font(Tema.letra(.footnote, .semibold))
                                    .foregroundStyle(Tema.lilaClaro)
                                    .contentTransition(.numericText())
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    Button {
                        pasando = true
                        Task { await enlace.sincronizar(forzar: true); pasando = false }
                    } label: {
                        Label(pasando ? "Pasándolo…" : "Pasarlo ahora", systemImage: "arrow.up.forward.app.fill")
                            .font(Tema.letra(.subheadline, .semibold))
                            .foregroundStyle(Tema.lilaClaro)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Capsule().fill(Tema.lila.opacity(0.16)))
                    }
                    .buttonStyle(EstiloPulsar())
                    .disabled(pasando)
                }
                .padding(16)
            }
            .tarjeta()
        }
    }

    // MARK: Este iPhone

    private var iphone: some View {
        VStack(alignment: .leading, spacing: 10) {
            TituloApartado(texto: "En este iPhone", icono: "iphone")
            VStack(spacing: 0) {
                interruptor("Flotar al salir de la app", "Sigo contigo en una ventanita al salir.", icono: "pip.fill", valor: $auto)
                    .onChange(of: auto) { _, v in flotante.ponerAuto(v) }
                separador
                interruptor("En la isla dinámica", "Lo que hago y mis preguntas, arriba y en la pantalla bloqueada.", icono: "capsule.fill", valor: $isla)
                    .onChange(of: isla) { _, v in if !v { Task { await actividad.terminar() } } }
            }
            .tarjeta()
        }
    }

    private func interruptor(_ titulo: String, _ texto: String, icono: String, valor: Binding<Bool>) -> some View {
        Toggle(isOn: valor) {
            HStack(spacing: 12) {
                Image(systemName: icono)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Tema.lilaClaro)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Tema.lila.opacity(0.16)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(titulo)
                        .font(Tema.letra(.body, .semibold))
                        .foregroundStyle(Tema.texto)
                    Text(texto)
                        .font(Tema.letra(.footnote))
                        .foregroundStyle(Tema.secundario)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(Tema.lila)
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    // MARK: Detalles

    @ViewBuilder
    private var detalles: some View {
        let ts = [flotante.modo, flotante.grabado, vigia.paquete, flotante.aviso, actividad.aviso].filter { !$0.isEmpty }
        if !ts.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                TituloApartado(texto: "Detalles", icono: "info.circle")
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(ts, id: \.self) { t in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(Tema.lila.opacity(0.6)).frame(width: 5, height: 5).offset(y: -2)
                            Text(t)
                                .font(Tema.letra(.footnote))
                                .foregroundStyle(Tema.secundario)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .tarjeta()
            }
        }
    }

    private var separador: some View {
        Rectangle().fill(Tema.borde).frame(height: 1).padding(.leading, 58)
    }
}

/// Una fila de cómo está el reloj: su icono, qué es y un sí (verde) o un no (gris).
struct FilaEstadoReloj: View {
    let texto: String
    let icono: String
    let ok: Bool
    var nota: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icono)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ok ? Tema.verdeClaro : Tema.secundario)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill((ok ? Tema.verde : Tema.secundario).opacity(0.16)))
            VStack(alignment: .leading, spacing: 2) {
                Text(texto)
                    .font(Tema.letra(.body, .medium))
                    .foregroundStyle(Tema.texto)
                if let nota {
                    Text(nota)
                        .font(Tema.letra(.caption))
                        .foregroundStyle(Tema.secundario)
                }
            }
            Spacer(minLength: 4)
            Image(systemName: ok ? "checkmark.circle.fill" : "minus.circle")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(ok ? Tema.verdeClaro : Tema.secundario.opacity(0.6))
                .contentTransition(.symbolEffect(.replace))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

/// Lo que dice WatchConnectivity del reloj (solo se lee).
struct EstadoRelojWC: Equatable {
    var emparejado = false
    var instalada = false
    var alcance = false

    static func leer() -> EstadoRelojWC {
        guard WCSession.isSupported() else { return EstadoRelojWC() }
        let s = WCSession.default
        guard s.activationState == .activated else { return EstadoRelojWC() }
        return EstadoRelojWC(emparejado: s.isPaired, instalada: s.isWatchAppInstalled, alcance: s.isReachable)
    }

    var resumen: String {
        if !emparejado { return "Sin reloj emparejado" }
        if !instalada { return "Falta la app en el reloj" }
        return alcance ? "Tu reloj está conectado" : "Tu reloj, emparejado"
    }
}
