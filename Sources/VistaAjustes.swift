import SwiftUI
import UIKit

// ============================================================================
// AJUSTES: estado de la sincronización, nombre, código del espacio, miembros,
// divisas y salir del espacio.
// ============================================================================

struct AjustesView: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @EnvironmentObject var divisas: ServicioDivisas
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var red = MonitorConexion.compartido

    @State private var nombre = ""
    @State private var confirmandoSalida = false

    private var idCorto: String {
        String(sesion.miId.prefix(8))
    }

    private var nombreCambiado: Bool {
        let limpio = nombre.recortado
        return !limpio.isEmpty && limpio != sesion.miNombre
    }

    /// «Ana y Luis» (o un texto general mientras cargan los miembros).
    private var textoMiembros: String {
        let nombres = almacen.miembros.map { $0.nombre.recortado }.filter { !$0.isEmpty }
        switch nombres.count {
        case 0: return "Vuestro espacio compartido"
        default: return Almacen.listaDeNombres(nombres)
        }
    }

    /// Al salir se abre el siguiente espacio del iPhone (si hay otro).
    private var siguienteEspacio: EspacioGuardado? {
        sesion.espacios.first(where: { $0.codigo != sesion.codigo })
    }

    var body: some View {
        NavigationStack {
            Form {
                // Cabecera de revista: el sello de la app y quiénes sois.
                Section {
                    HStack(spacing: 14) {
                        SelloMarca(lado: 56)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(sesion.espacios.count > 1
                                 ? "\(sesion.espacioActual?.emojiVisible ?? "") \(sesion.espacioActual?.tituloVisible ?? "Nuestras Escapadas")"
                                 : "Nuestras Escapadas")
                                .font(.titular(.title3))
                                .foregroundStyle(Tema.tinta)
                            Text(textoMiembros)
                                .font(.subheadline)
                                .foregroundStyle(Tema.tintaSuave)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                // Título, emoji y pareja o grupo de amigos (Espacios.swift).
                SeccionEspacio()

                // Empresa: dieta diaria y hotel por noche (GastosEmpresa.swift).
                if almacen.esEmpresa {
                    SeccionPoliticaGastos()
                }

                Section("Sincronización") {
                    HStack {
                        // Verde solo si la nube ha contestado de verdad; rojo si algo la bloquea.
                        Circle()
                            .fill(almacen.nubeConProblemas ? Color.red : (almacen.nubeAlDia ? Tema.salvia : Tema.ambar))
                            .frame(width: 10, height: 10)
                        Text(almacen.textoEstadoNube)
                            .font(.subheadline)
                    }
                    if !red.hayConexion || almacen.subidaRetrasada || almacen.nubeConProblemas {
                        BannerSinConexion()
                    }
                    // La nube gratis está casi llena (EspacioNube.swift).
                    AvisoEspacioNube()
                    // Por qué no sincroniza o el mapa sale gris (Diagnostico.swift).
                    NavigationLink {
                        DiagnosticoView()
                    } label: {
                        Label("Diagnóstico", systemImage: "stethoscope")
                    }
                }

                Section {
                    NavigationLink {
                        FechasEspecialesView()
                    } label: {
                        HStack {
                            Label("Fechas especiales", systemImage: "heart.circle.fill")
                            Spacer()
                            if !almacen.fechasEspeciales.isEmpty {
                                Text("\(almacen.fechasEspeciales.count)")
                                    .foregroundStyle(Tema.tintaSuave)
                            }
                        }
                    }
                } footer: {
                    Text("Aniversarios, cumpleaños… Os avisaremos en Próximas cuando falte poco para planear una escapada.")
                }

                Section {
                    TextField("Tu nombre", text: $nombre)
                    if nombreCambiado {
                        Button("Guardar nombre") {
                            sesion.cambiarNombre(nombre)
                            almacen.registrarMiembro(id: sesion.miId, nombre: sesion.miNombre)
                        }
                    }
                    HStack {
                        Text("ID de este iPhone")
                        Spacer()
                        Text(idCorto)
                            .font(.caption.monospaced())
                            .foregroundStyle(Tema.tintaSuave)
                    }
                } header: {
                    Text("Este iPhone")
                } footer: {
                    Text("Cada iPhone tiene su propio ID único; así se sabe quién pagó cada gasto y a quién toca cada tarea.")
                }

                Section {
                    HStack {
                        Text(sesion.codigo)
                            .font(.body.monospaced().bold())
                            .textSelection(.enabled)
                        Spacer()
                        Button {
                            UIPasteboard.general.string = sesion.codigo
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.borderless)
                    }
                    ShareLink(item: "Únete a nuestras escapadas con este código: \(sesion.codigo)") {
                        Label(almacen.esGrupo ? "Compartir código con el grupo" : "Compartir código con mi pareja",
                              systemImage: "square.and.arrow.up")
                    }
                } header: {
                    Text("Código del espacio")
                } footer: {
                    Text(almacen.esGrupo
                         ? "Cada amigo lo escribe al abrir la app (o en «Añadir otro espacio» si ya la usa). No lo publiquéis. Cuando estéis todos dentro, cerrad el espacio en «Seguridad» y nadie más podrá entrar aunque tenga el código."
                         : "Tu pareja lo escribe al abrir la app por primera vez. No lo publiques. Cuando estéis los dos dentro, cierra el espacio en «Seguridad» y nadie más podrá entrar aunque tenga el código.")
                }

                Section("Miembros") {
                    if almacen.miembros.isEmpty {
                        Text("Cargando…")
                            .foregroundStyle(Tema.tintaSuave)
                    }
                    ForEach(almacen.miembros) { m in
                        HStack {
                            // Los mismos colores que en las tareas: coral tú y azul marino tu pareja.
                            Image(systemName: m.id == sesion.miId ? "person.fill" : "person")
                                .foregroundStyle(m.id == sesion.miId ? Tema.coral : Tema.marino)
                            Text(m.nombre)
                                .foregroundStyle(Tema.tinta)
                            Spacer()
                            if m.id == sesion.miId {
                                Chip(texto: "Tú")
                            }
                        }
                    }
                    if !almacen.hayPareja(miId: sesion.miId) && !almacen.miembros.isEmpty {
                        Text(almacen.esGrupo ? "Aún no se ha unido nadie más. Pasad el código de arriba." : "Aún no se ha unido tu pareja. Pásale el código de arriba.")
                            .font(.caption)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                }

                SeccionSeguridad()

                // Tus espacios en la web y en tus otros iPhones (SincroEspacios.swift).
                SeccionDispositivos()

                SeccionAjustesAvisos()

                SeccionCopiaSeguridad()

                // Copia semanal en Archivos (CopiaAutomatica.swift).
                SeccionCopiaAutomatica()

                // Guardar ideas desde el botón Compartir de TikTok, Instagram… (CompartirAtajo.swift).
                SeccionCompartirAtajo()

                // Etiqueta de la DGT para las zonas de bajas emisiones (ZonasTrafico.swift).
                SeccionVuestroCoche()

                SeccionClaveVuelos()

                // Qué app se abre en «Cómo llegar» e «Ir»: Google Maps o Apple Maps (UbicacionPlanes.swift).
                SeccionMapasPreferidos()

                // Mapa del día del Plan con Google Maps (MapaGoogle.swift).
                SeccionClaveMapas()

                Section {
                    Button {
                        Task { await divisas.actualizar() }
                    } label: {
                        HStack {
                            Label("Actualizar tasas de cambio", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if divisas.cargando {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(divisas.cargando)

                    if let fecha = divisas.ultimaActualizacion {
                        Text("Última actualización: \(fecha.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                    if let error = divisas.errorUltimaCarga {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(Tema.ambar)
                    }
                } header: {
                    Text("Divisas")
                } footer: {
                    Text("Las tasas son orientativas y se pueden corregir a mano al añadir cada gasto.")
                }

                Section {
                    Button(role: .destructive) {
                        confirmandoSalida = true
                    } label: {
                        Label("Salir de este espacio", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } footer: {
                    Text(siguienteEspacio.map { "No borra ningún viaje: siguen guardados en la nube. Podrás volver a entrar con el código. Se abrirá «\($0.tituloVisible)»." }
                         ?? "No borra ningún viaje: siguen guardados en la nube. Podrás volver a entrar con el código.")
                }

                // Solo el admin: borrar el espacio entero para todos (AdminEspacio.swift).
                if almacen.soyAdmin {
                    SeccionBorrarEspacio { dismiss() }
                }
            }
            .fondoPapel()
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .onAppear { nombre = sesion.miNombre }
            // Una vez al día se mide cuánto ocupáis de la nube gratis (EspacioNube.swift).
            .task {
                await EspacioNube.compartido.medirSiHaceFalta(codigo: sesion.codigo, almacen: almacen, antiguedad: 24 * 3600)
            }
            .onDisappear {
                // Por si se cambiaron los avisos: reprogramarlos con lo último.
                Task { await Avisos.compartido.reprogramar(almacen: almacen, miId: sesion.miId) }
            }
            .confirmationDialog("¿Salir de este espacio?", isPresented: $confirmandoSalida, titleVisibility: .visible) {
                Button("Salir", role: .destructive) {
                    let codigoQueSeVa = sesion.codigo
                    Task { await Avisos.compartido.quitarAvisos(deEspacio: codigoQueSeVa) }
                    almacen.desconectar()
                    sesion.salir()
                    dismiss()
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text(almacen.soyAdmin && almacen.accesos.count > 1
                     ? "Eres el admin: antes pásaselo a otro iPhone en Seguridad (desliza su iPhone a la derecha) o nadie podrá borrar el espacio. Apunta el código \(sesion.codigo) para poder volver a entrar."
                     : "Apunta el código \(sesion.codigo) antes de salir para poder volver a entrar.")
            }
        }
    }
}

// ============================================================================
// SEGURIDAD: cerrar el espacio a iPhones nuevos y ver qué iPhones tienen acceso.
// ============================================================================

struct SeccionSeguridad: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @State private var revocando: Acceso? = nil
    @State private var pasandoAdmin: Acceso? = nil

    /// Lo del admin, al final del pie (AdminEspacio.swift).
    private var textoPieAdmin: String {
        if almacen.soyAdmin {
            return " 🗝️ Eres el admin: solo tú puedes borrar el espacio entero. Desliza otro iPhone a la derecha para pasarle el admin."
        }
        if almacen.puedoHacermeAdmin {
            return " Este espacio no tiene admin: como este iPhone es el que lleva más tiempo dentro, puede serlo."
        }
        return ""
    }

    private var textoPieSeguridad: String {
        if almacen.esEmpresa {
            let estado = almacen.espacioCerrado
                ? "🔒 Cerrado: nadie nuevo puede entrar aunque tenga el código; los gestores aceptan las peticiones."
                : "🔓 Abierto: cualquiera con el código puede unirse. Cerradlo cuando esté todo el equipo."
            return estado + (almacen.soyGestor
                ? " Desliza un iPhone a la derecha para hacerlo gestor (o quitárselo) y a la izquierda para quitarle el acceso."
                : " Solo los gestores de viajes cambian esto.")
        }
        if almacen.espacioCerrado {
            return "🔒 Cerrado: aunque alguien tenga el código, no podrá entrar. Si cambiáis de iPhone o reinstaláis la app, el iPhone nuevo puede pedir permiso: aquí y en Próximas sale su petición, con un número para comprobar que es vuestro."
        }
        if almacen.esGrupo {
            return "🔓 Abierto: cualquiera con el código puede unirse. Un grupo no se cierra solo: cerradlo cuando estéis todos dentro. Desliza un iPhone para quitarle el acceso."
        }
        if almacen.cierreAutomaticoHecho {
            return "🔓 Abierto: cualquiera con el código puede unirse. Ya se cerró solo una vez; ahora lo habéis abierto vosotros y no se volverá a cerrar solo. Desliza un iPhone para quitarle el acceso."
        }
        return "🔓 Abierto: cualquiera con el código puede unirse. Se cerrará solo en cuanto estéis los dos dentro. Desliza un iPhone para quitarle el acceso."
    }

    var body: some View {
        let cerrado = Binding(
            get: { almacen.espacioCerrado },
            set: { almacen.cambiarCierre($0) }
        )

        Section {
            Toggle(isOn: cerrado) {
                Label("Cerrar a iPhones nuevos", systemImage: almacen.espacioCerrado ? "lock.fill" : "lock.open")
            }
            .disabled(!almacen.soyGestor)       // en una empresa, solo los gestores

            // iPhones que piden entrar con el espacio cerrado (PedirEntrada.swift).
            if almacen.soyGestor {
                FilasSolicitudesEntrada()
            }

            // Espacios de antes, sin admin: lo reclama el iPhone más antiguo (AdminEspacio.swift).
            if almacen.puedoHacermeAdmin {
                Button {
                    almacen.hacermeAdmin()
                } label: {
                    Label("Hacerme admin del espacio", systemImage: "key.fill")
                }
            }

            ForEach(almacen.accesos.sorted { $0.creadoEn < $1.creadoEn }) { acceso in
                HStack {
                    Image(systemName: "iphone")
                        .foregroundStyle(Tema.tintaSuave)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(acceso.nombre.isEmpty ? "iPhone sin nombre" : acceso.nombre)
                        Text("Desde el \(acceso.creadoEn.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption2)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                    Spacer()
                    if acceso.id == almacen.admin {
                        Chip(texto: "Admin", color: Tema.coral)
                    }
                    if almacen.esEmpresa && almacen.gestores.contains(acceso.id) {
                        Chip(texto: "Gestor", color: Tema.marino)
                    }
                    if acceso.id == almacen.miUid {
                        Chip(texto: "Este iPhone")
                    }
                }
                .swipeActions(edge: .trailing) {
                    // Al admin no le quita el acceso nadie (él sí puede salir).
                    if acceso.id != almacen.miUid && almacen.soyGestor && acceso.id != almacen.admin {
                        Button(role: .destructive) {
                            revocando = acceso
                        } label: {
                            Label("Quitar", systemImage: "xmark.circle")
                        }
                    }
                }
                // Empresa: un gestor nombra a otros gestores o se lo quita (siempre queda uno).
                .swipeActions(edge: .leading) {
                    if almacen.esEmpresa && almacen.soyGestor {
                        if almacen.gestores.contains(acceso.id) {
                            if !Almacen.quedariaSinGestores(almacen.gestores, quitando: acceso.id) {
                                Button {
                                    almacen.cambiarGestor(uid: acceso.id, gestor: false)
                                } label: {
                                    Label("Quitar gestor", systemImage: "person.badge.minus")
                                }
                                .tint(Tema.ambar)
                            }
                        } else {
                            Button {
                                almacen.cambiarGestor(uid: acceso.id, gestor: true)
                            } label: {
                                Label("Hacer gestor", systemImage: "person.badge.key")
                            }
                            .tint(Tema.marino)
                        }
                    }
                    // El admin se lo pasa a otro iPhone de dentro.
                    if almacen.soyAdmin && acceso.id != almacen.miUid {
                        Button {
                            pasandoAdmin = acceso
                        } label: {
                            Label("Hacer admin", systemImage: "key.fill")
                        }
                        .tint(Tema.coral)
                    }
                }
            }
        } header: {
            Text("Seguridad")
        } footer: {
            Text(textoPieSeguridad + textoPieAdmin)
        }
        .confirmationDialog("¿Pasar el admin a «\(pasandoAdmin.map { $0.nombre.isEmpty ? "iPhone sin nombre" : $0.nombre } ?? "")»?", isPresented: Binding(
            get: { pasandoAdmin != nil },
            set: { if !$0 { pasandoAdmin = nil } }
        ), titleVisibility: .visible) {
            Button("Pasar el admin") {
                if let a = pasandoAdmin { almacen.pasarAdmin(a: a) }
                pasandoAdmin = nil
            }
            Button("Cancelar", role: .cancel) { pasandoAdmin = nil }
        } message: {
            Text(almacen.esEmpresa
                 ? "Será el admin (y gestor) y el único que pueda borrar el espacio entero. Tú dejarás de poder hacerlo."
                 : "Será el único que pueda borrar el espacio entero. Tú dejarás de poder hacerlo.")
        }
        .confirmationDialog("¿Quitar el acceso a este iPhone?", isPresented: Binding(
            get: { revocando != nil },
            set: { if !$0 { revocando = nil } }
        ), titleVisibility: .visible) {
            Button("Quitar acceso", role: .destructive) {
                if let a = revocando { almacen.revocarAcceso(a) }
                revocando = nil
            }
            Button("Cancelar", role: .cancel) { revocando = nil }
        } message: {
            Text("Dejará de ver y editar vuestros viajes. Si el espacio está abierto, podrá volver a entrar con el código.")
        }
    }
}
