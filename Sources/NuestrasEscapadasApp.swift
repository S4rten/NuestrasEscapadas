import SwiftUI
import UIKit
import FirebaseCore
import FirebaseFirestore

@main
struct NuestrasEscapadasApp: App {
    @StateObject private var sesion = Sesion()
    // @Observable: cada pantalla se redibuja solo con lo que usa del almacén.
    @State private var almacen: Almacen
    @StateObject private var divisas = ServicioDivisas()
    private let firebaseListo: Bool

    init() {
        // Estilo «revista de viajes» (Tema.swift): títulos con letra de revista y pestañas en coral.
        Tema.configurarApariencia()
        if Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
            if FirebaseApp.app() == nil {
                FirebaseApp.configure()
                // Copia local más grande (300 MB) para que viajes y fotos estén disponibles sin conexión.
                // Debe hacerse antes de usar Firestore por primera vez.
                let ajustes = Firestore.firestore().settings
                ajustes.cacheSettings = PersistentCacheSettings(sizeBytes: NSNumber(value: 300 * 1024 * 1024))
                Firestore.firestore().settings = ajustes
            }
            firebaseListo = true
        } else {
            firebaseListo = false
        }
        // Se crea una sola vez, al abrir la app (como antes con @StateObject).
        _almacen = State(initialValue: Almacen())
    }

    var body: some Scene {
        WindowGroup {
            RaizView(firebaseListo: firebaseListo)
                .environmentObject(sesion)
                .environment(almacen)
                .environmentObject(divisas)
        }
    }
}

/// Decide qué pantalla se ve: error de configuración, bienvenida o la app.
struct RaizView: View {
    @EnvironmentObject var sesion: Sesion
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var divisas: ServicioDivisas
    /// Enlaces que llegan desde el atajo «Guardar en Escapadas» (CompartirAtajo.swift).
    @ObservedObject private var enlaces = EnlaceCompartido.compartido
    /// Tus espacios en la web y en tus otros iPhones (SincroEspacios.swift).
    @ObservedObject private var sincro = SincroEspacios.compartido
    /// Para abrir el anuario al tocar su aviso del 31 de diciembre.
    @ObservedObject private var avisos = Avisos.compartido
    /// Al volver a la app se mira si ya es otro día.
    @Environment(\.scenePhase) private var fase
    let firebaseListo: Bool

    /// Cambia cuando la nube confirma los datos o cambian los planes de un día.
    private var revisionPlanesCalendario: String {
        let ids: [String] = almacen.planes.map(\.id).sorted()
        return "\(almacen.nubeConfirmada)|" + ids.joined(separator: ",")
    }

    var body: some View {
        Group {
            if !firebaseListo {
                ErrorConfiguracionView()
            } else if !sesion.estaConfigurada {
                BienvenidaView()
            } else {
                InicioView()
                    // Al cambiar de espacio (Espacios.swift) todo empieza de cero: pestañas,
                    // pantallas abiertas y hojas.
                    .id(sesion.codigo)
                    // «Plan borrado · Deshacer» (AvisoDeshacer.swift), encima de las pestañas,
                    // y encima de él «No se pudo guardar…» si la nube rechaza algo (FallosNube.swift).
                    .overlay(alignment: .bottom) {
                        VStack(spacing: 8) {
                            AvisoFalloNube()
                            AvisoDeshacer()
                        }
                        .padding(.bottom, 58)
                    }
                    // «El admin ha borrado este espacio» (AdminEspacio.swift).
                    .avisoEspacioBorrado()
                    .task(id: sesion.codigo) {
                        Calendario.espacioActual = sesion.codigo
                        await almacen.conectar(codigo: sesion.codigo, miId: sesion.miId, miNombre: sesion.miNombre)
                    }
                    // Título, emoji y tipo del espacio: lo creado aquí se sube; lo de la nube se
                    // copia en la lista del iPhone (para el selector de espacios).
                    .task(id: "\(sesion.codigo)|\(almacen.espacioConfirmado)|\(almacen.tipoEspacio.rawValue)|\(almacen.tituloEspacio)|\(almacen.emojiEspacio)") {
                        guard almacen.espacioConfirmado, almacen.codigoActual == sesion.codigo,
                              let e = sesion.espacioActual else { return }
                        if e.datosPorSubir {
                            // Creado en este iPhone: además, pasa a ser su admin.
                            almacen.guardarDatosEspacio(titulo: e.titulo, emoji: e.emoji, tipo: e.tipo, comoCreador: true)
                            sesion.marcarDatosSubidos(codigo: e.codigo)
                        } else {
                            sesion.actualizarDatos(codigo: e.codigo, titulo: almacen.tituloEspacio,
                                                   emoji: almacen.emojiEspacio, tipo: almacen.tipoEspacio)
                        }
                    }
                    .task {
                        await divisas.actualizarSiHaceFalta()
                    }
                    // Avisos del iPhone: se reprograman (1,5 s después) cada vez que cambia algo.
                    .task(id: "\(sesion.miId)|\(almacen.firmaAvisos)") {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        if Task.isCancelled || !almacen.escapadasCargadas { return }
                        await Avisos.compartido.reprogramar(almacen: almacen, miId: sesion.miId)
                        // Si el otro ha cambiado un plan que tenías en el calendario, se actualiza.
                        await Calendario.sincronizar(almacen.planes)
                    }
                    // Si el otro ha borrado un plan que tenías en el calendario, tu evento también
                    // se va. Solo con los datos ya confirmados por la nube (PlanesSueltos.swift).
                    .task(id: revisionPlanesCalendario) {
                        guard almacen.nubeConfirmada else { return }
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        if Task.isCancelled || !almacen.nubeConfirmada { return }
                        await Calendario.quitarPlanesBorrados(almacen.planes, espacio: sesion.codigo,
                                                              soloUnEspacio: sesion.espacios.count <= 1)
                    }
                    // Un plan sorpresa se desvela justo a su hora (PlanesSueltos.swift).
                    .task(id: almacen.proximaRevelacion) {
                        guard let cuando = almacen.proximaRevelacion else { return }
                        let falta = cuando.timeIntervalSinceNow
                        if falta > 0 {
                            try? await Task.sleep(nanoseconds: UInt64(min(falta, 7 * 24 * 3600) * 1_000_000_000) + 500_000_000)
                        }
                        if Task.isCancelled { return }
                        almacen.marcarRevelacion()
                    }
                    // El espacio se cierra solo en cuanto estáis los dos (Almacen.cerrarSiYaEstaisLosDos).
                    .task(id: "\(almacen.miembros.count)|\(almacen.espacioCerrado)|\(almacen.cierreAutomaticoHecho)|\(almacen.nubeConfirmada)|\(almacen.espacioConfirmado)") {
                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                        if Task.isCancelled { return }
                        almacen.cerrarSiYaEstaisLosDos()
                    }
                    // Copia automática semanal (CopiaAutomatica.swift), cuando ya han llegado los datos.
                    .task(id: almacen.escapadasCargadas) {
                        guard almacen.escapadasCargadas else { return }
                        // Espera (como mucho 30 s) a que lleguen todas las colecciones.
                        var esperas = 0
                        while !almacen.todoCargado && esperas < 30 && !Task.isCancelled {
                            try? await Task.sleep(nanoseconds: 1_000_000_000)
                            esperas += 1
                        }
                        if Task.isCancelled || !almacen.todoCargado { return }
                        await CopiaAutomatica.hacerSiToca(almacen: almacen, codigo: sesion.codigo)
                    }
                    // Compartido desde TikTok, Instagram o Maps con el atajo (CompartirAtajo.swift).
                    .sheet(item: $enlaces.pendiente) { t in
                        GuardarEnlaceCompartidoView(texto: t.texto)
                    }
                    // «Ya está vuestro año en escapadas» (aviso del 31 de diciembre, Avisos.swift).
                    .sheet(isPresented: $avisos.abrirAnuario) {
                        NavigationStack {
                            AnoEnEscapadasView()
                                .toolbar {
                                    ToolbarItem(placement: .confirmationAction) {
                                        Button("Listo") { avisos.abrirAnuario = false }
                                    }
                                }
                        }
                    }
            }
        }
        // Botones, interruptores y enlaces en el coral de la marca (además del AccentColor).
        .tint(Tema.coral)
        .onAppear {
            // Que los avisos también se vean con la app abierta.
            Avisos.compartido.configurar()
            abrirEspacioDelAviso()
        }
        // Un aviso de otro espacio (los amigos, la pareja…): primero se cambia a ese espacio.
        .onChange(of: avisos.espacioPendiente) { _, _ in abrirEspacioDelAviso() }
        // Un día nuevo (al volver a la app otro día, a medianoche con la app abierta o al
        // cambiar de zona horaria): Próximas, el Plan y los avisos se ponen al día.
        .onChange(of: fase) { _, nueva in
            if nueva == .active {
                almacen.comprobarDia()
                almacen.marcarRevelacion()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            almacen.comprobarDia()
        }
        // Cierres inesperados (RegistroCierres.swift): al abrir se mira si la última vez se
        // cerró sola, y se apunta cuándo está la app en primer plano.
        .onChange(of: fase, initial: true) { _, nueva in
            RegistroCierres.compartido.cambioDeFase(nueva)
        }
        // Tus espacios en todos tus dispositivos (SincroEspacios.swift): se escucha tu lista
        // personal y lo que añades o quitas aquí se apunta en ella.
        .task {
            if firebaseListo { sincro.arrancar(sesion: sesion) }
        }
        .onChange(of: sesion.espacios.map(\.codigo)) { _, _ in
            sincro.cambiosEnEsteDispositivo()
        }
        // Con el espacio ya leído de la nube, tus otros dispositivos reciben acceso (como tú).
        .task(id: "\(sesion.codigo)|\(almacen.nubeConfirmada)|\(almacen.accesos.count)|\(sincro.otrosDispositivos.map(\.id).joined(separator: ","))") {
            guard firebaseListo, !sincro.otrosDispositivos.isEmpty else { return }
            almacen.darAccesoA(sincro.otrosDispositivos)
        }
    }

    private func abrirEspacioDelAviso() {
        guard let c = avisos.espacioPendiente else { return }
        avisos.espacioPendiente = nil
        if c != sesion.codigo && sesion.espacios.contains(where: { $0.codigo == c }) {
            sesion.cambiar(a: c)
        }
    }
}

struct ErrorConfiguracionView: View {
    var body: some View {
        ContentUnavailableView {
            Label("Falta la configuración de Firebase", systemImage: "exclamationmark.triangle.fill")
        } description: {
            Text("No se encuentra GoogleService-Info.plist dentro de la app. Súbelo a la raíz del repositorio de GitHub y vuelve a compilar.")
        }
        .padding()
    }
}
