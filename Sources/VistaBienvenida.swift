import SwiftUI

/// Primera pantalla: cada persona escribe su nombre y crea o se une al espacio compartido.
/// Con `anadiendo`, es la hoja para añadir otro espacio (los amigos…) sin salir del actual.
struct BienvenidaView: View {
    @EnvironmentObject var sesion: Sesion
    @Environment(Almacen.self) var almacen
    @Environment(\.dismiss) private var dismiss
    var anadiendo = false

    @State private var tipo: TipoEspacio = .pareja
    @State private var titulo = ""
    @State private var emoji = ""

    enum Modo: String, CaseIterable, Identifiable {
        case crear = "Crear espacio nuevo"
        case unirme = "Tengo un código"
        var id: String { rawValue }
    }

    @State private var nombre = ""
    @State private var modo: Modo = .crear
    @State private var codigoNuevo = Sesion.generarCodigo()
    @State private var codigoIntroducido = ""
    @State private var consultando = false
    @State private var mensajeError: String? = nil
    @State private var miembrosEncontrados: [Miembro] = []
    @State private var mostrandoQuienEres = false
    @State private var mostrandoConfirmarNuevo = false
    /// El espacio está cerrado a iPhones nuevos: se puede pedir permiso (PedirEntrada.swift).
    @State private var accesoDenegado = false

    private var codigoActual: String {
        modo == .crear ? codigoNuevo : Sesion.normalizar(codigoIntroducido)
    }

    private var puedeContinuar: Bool {
        !nombre.recortado.isEmpty && Sesion.codigoValido(codigoActual) && !consultando
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // Portada: el sello de la app y el nombre con letra de revista.
                    VStack(spacing: 14) {
                        SelloMarca(lado: 112)
                            .rotationEffect(.degrees(-6))
                            .padding(.top, 12)
                            .padding(.bottom, 4)
                        Text("Nuestras Escapadas")
                            .font(.titular(.largeTitle))
                            .foregroundStyle(Tema.tinta)
                            .multilineTextAlignment(.center)
                        Text("Vuestros viajes, planes y gastos, sincronizados entre los dos iPhones.")
                            .font(.subheadline)
                            .foregroundStyle(Tema.tintaSuave)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                Section("Tu nombre") {
                    TextField(anadiendo ? "Cómo te ven en este espacio (ej: Álex)" : "Cómo te ve tu pareja (ej: Álex)", text: $nombre)
                        .textInputAutocapitalization(.words)
                        .listRowBackground(Tema.tarjeta)
                }

                Section {
                    Picker("Espacio", selection: $modo) {
                        ForEach(Modo.allCases) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Tema.tarjeta)

                    if modo == .crear {
                        datosEspacioNuevo
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Código de vuestro espacio")
                                .font(.caption)
                                .foregroundStyle(Tema.tintaSuave)
                            Text(codigoNuevo)
                                .font(.title3.bold().monospaced())
                                .foregroundStyle(Tema.coral)
                                .textSelection(.enabled)
                            Text(tipo == .grupo
                                 ? "Cada amigo tendrá que escribir este código en su iPhone. Podrás volver a verlo en Ajustes."
                                 : "Tu pareja tendrá que escribir este código en su iPhone. Podrás volver a verlo en Ajustes.")
                                .font(.caption)
                                .foregroundStyle(Tema.tintaSuave)
                        }
                        .listRowBackground(Tema.tarjeta)
                    } else {
                        TextField("Código (ej: K7QM-X2PD-9TRW)", text: $codigoIntroducido)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.body.monospaced())
                            .listRowBackground(Tema.tarjeta)
                    }
                } header: {
                    Text("Espacio compartido")
                } footer: {
                    if modo == .unirme {
                        Text("Pide el código a quien creó el espacio: lo ve en Ajustes (el círculo de arriba a la izquierda).")
                    }
                }

                if let mensajeError {
                    Section {
                        BannerError(mensaje: mensajeError)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }

                // Espacio cerrado: pedir permiso a tu pareja (PedirEntrada.swift).
                if accesoDenegado && modo == .unirme {
                    Section {
                        TarjetaPedirEntrada(codigo: Sesion.normalizar(codigoIntroducido), miId: sesion.idBase,
                                            nombre: nombre.recortado, reconectar: false)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }

                Section {
                    Button {
                        continuar()
                    } label: {
                        HStack(spacing: 8) {
                            if consultando {
                                ProgressView()
                                    .tint(Color.white)
                            }
                            Text(modo == .crear ? "Crear y empezar" : "Unirme")
                        }
                    }
                    .buttonStyle(EstiloBotonPrincipal())
                    .disabled(!puedeContinuar)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                // Primera vez en este iPhone pero ya usas la web u otro iPhone (SincroEspacios.swift).
                if !anadiendo {
                    SeccionTraerEspacios()
                }
            }
            .fondoPapel()
            .navigationTitle(anadiendo ? "Otro espacio" : "Bienvenidos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if anadiendo {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancelar") { dismiss() }
                    }
                }
            }
            .onAppear {
                if nombre.isEmpty { nombre = sesion.miNombre }
                // Quien ya tiene su espacio de pareja suele añadir uno de amigos.
                if anadiendo && sesion.espacios.contains(where: { $0.tipo == .pareja }) { tipo = .grupo }
            }
            // Ya le han dejado entrar: se sigue como al pulsar «Unirme» («¿Quién eres?»).
            .onChange(of: almacen.peticion) { _, nueva in
                if nueva == .admitida && modo == .unirme {
                    continuar()
                }
            }
            .confirmationDialog("¿Quién eres?", isPresented: $mostrandoQuienEres, titleVisibility: .visible) {
                ForEach(miembrosEncontrados) { m in
                    Button("Soy \(m.nombre)") { entrarComo(m) }
                }
                Button("Soy una persona nueva") { entrarNuevo() }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Este espacio ya lo usan otras personas. Si ya estabas (por ejemplo, has reinstalado la app), elige tu nombre para recuperar tus gastos.")
            }
            .alert("Ese código es nuevo", isPresented: $mostrandoConfirmarNuevo) {
                Button("Crear espacio con este código") { entrarNuevo() }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Todavía no hay nadie con ese código. Si esperabas ver vuestros viajes, revisa que lo has escrito bien.")
            }
        }
    }

    /// Crear: con quién es el espacio, su título y su emoji (los ven todos).
    @ViewBuilder
    private var datosEspacioNuevo: some View {
        Picker("Con quién", selection: $tipo) {
            ForEach(TipoEspacio.allCases) { t in
                Text(t.etiqueta).tag(t)
            }
        }
        .listRowBackground(Tema.tarjeta)
        HStack(spacing: 10) {
            TextField(tipo.emojiPorDefecto, text: $emoji)
                .frame(width: 44)
                .multilineTextAlignment(.center)
                .onChange(of: emoji) { _, nuevo in
                    if nuevo.count > 1, let ultimo = nuevo.last { emoji = String(ultimo) }
                }
            TextField(tipo.tituloPorDefecto, text: $titulo)
                .textInputAutocapitalization(.sentences)
        }
        .listRowBackground(Tema.tarjeta)
    }

    private func continuar() {
        mensajeError = nil
        if modo == .crear {
            sesion.entrar(nombre: nombre, codigo: codigoNuevo, nuevo: true, tipo: tipo, titulo: titulo, emoji: emoji)
            if anadiendo { dismiss() }
            return
        }
        let codigo = Sesion.normalizar(codigoIntroducido)
        // Ya está en este iPhone: solo se abre.
        if anadiendo && sesion.espacios.contains(where: { $0.codigo == codigo }) {
            sesion.cambiar(a: codigo)
            dismiss()
            return
        }
        consultando = true
        Task {
            do {
                let encontrados = try await almacen.consultarMiembros(codigo: codigo, miId: sesion.idBase, nombre: nombre.recortado)
                consultando = false
                accesoDenegado = false
                if encontrados.isEmpty {
                    mostrandoConfirmarNuevo = true
                } else {
                    miembrosEncontrados = encontrados
                    mostrandoQuienEres = true
                }
            } catch {
                consultando = false
                mensajeError = Almacen.mensajeAcceso(error)
                accesoDenegado = Almacen.esAccesoDenegado(error)
            }
        }
    }

    private func entrarComo(_ miembro: Miembro) {
        sesion.entrar(nombre: miembro.nombre, codigo: codigoIntroducido, id: miembro.id)
        if anadiendo { dismiss() }
    }

    /// Unirse a un código en el que aún no hay nadie: se crea con lo elegido.
    private func entrarNuevo() {
        sesion.entrar(nombre: nombre, codigo: codigoIntroducido)
        if anadiendo { dismiss() }
    }
}
