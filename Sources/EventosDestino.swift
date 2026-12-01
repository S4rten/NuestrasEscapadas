import SwiftUI
import UIKit

// ============================================================================
// QUÉ PASA ALLÍ ESOS DÍAS (pestaña Lista): conciertos, partidos, teatro y
// espectáculos en el destino durante vuestras fechas (25 km a la redonda).
//  · Sale de Ticketmaster (Discovery API), con una clave gratuita que se pega
//    una vez en Ajustes › Conciertos y eventos (5.000 consultas al día). Va en el
//    documento del espacio, como la de vuelos: la usan los dos iPhones.
//  · Solo se envían la zona (geohash del destino) y las fechas del viaje.
//  · Cada evento: entradas, guardarlo en las ideas o pasarlo al Plan.
// ============================================================================

struct EventoDestino: Identifiable, Equatable {
    let id: String
    let nombre: String
    let dia: String                         // "2026-12-05" (día local del evento)
    let hora: String                        // "20:00" o ""
    let segmento: String                    // Music, Sports, Arts & Theatre, Film…
    let genero: String
    let recinto: String
    let latitud: Double?
    let longitud: Double?
    let enlace: URL?
    let imagen: URL?
    let precioDesde: Double?
    let moneda: String
    let estado: String                      // onsale, offsale, cancelled, postponed, rescheduled

    var emoji: String {
        switch segmento {
        case "Music": return "🎵"
        case "Sports": return "🏟️"
        case "Arts & Theatre": return "🎭"
        case "Film": return "🎬"
        default: return "✨"
        }
    }

    var categoria: String {
        switch segmento {
        case "Music": return "Música"
        case "Sports": return "Deportes"
        case "Arts & Theatre": return "Teatro y espectáculos"
        case "Film": return "Cine"
        default: return "Otros"
        }
    }

    /// El día como fecha (en el calendario del iPhone).
    var fecha: Date? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: dia)
    }

    var textoEstado: String? {
        switch estado {
        case "cancelled": return "❌ Cancelado"
        case "postponed": return "⏸️ Aplazado"
        case "rescheduled": return "🔁 Cambiado de fecha"
        case "offsale": return "Sin entradas a la venta"
        default: return nil
        }
    }
}

@MainActor
final class ServicioEventos: ObservableObject {
    static let compartido = ServicioEventos()

    enum Estado: Equatable {
        case cargando
        case listo
        case claveNoValida
        case fallo(String)
    }

    enum Prueba {
        case buena
        case claveNoValida
        case fallo(String)
    }

    @Published private(set) var eventos: [String: [EventoDestino]] = [:]   // por escapada
    @Published private(set) var estados: [String: Estado] = [:]
    private var consultado: [String: (firma: String, fecha: Date)] = [:]

    /// Pide los eventos (como mucho una vez cada 12 h por viaje, salvo `forzar`).
    func cargar(_ e: Escapada, clave: String, forzar: Bool = false) async {
        let limpia = clave.recortado
        guard !limpia.isEmpty, let lat = e.latitud, let lon = e.longitud else { return }
        let firma = "\(String(format: "%.3f,%.3f", lat, lon))|\(e.fechaInicio.timeIntervalSince1970)|\(e.fechaFin.timeIntervalSince1970)|\(limpia.prefix(6))"
        if !forzar, let c = consultado[e.id], c.firma == firma, Date().timeIntervalSince(c.fecha) < 12 * 3600 { return }
        if estados[e.id] == .cargando { return }

        let desde = e.fechaInicio.inicioDelDia
        let hasta = e.fechaFin.inicioDelDia.sumando(dias: 1).addingTimeInterval(-1)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        var c = URLComponents(string: "https://app.ticketmaster.com/discovery/v2/events.json")
        c?.queryItems = [
            URLQueryItem(name: "apikey", value: limpia),
            URLQueryItem(name: "geoPoint", value: Self.geohash(lat: lat, lon: lon)),
            URLQueryItem(name: "radius", value: "25"),
            URLQueryItem(name: "unit", value: "km"),
            URLQueryItem(name: "startDateTime", value: iso.string(from: desde)),
            URLQueryItem(name: "endDateTime", value: iso.string(from: hasta)),
            URLQueryItem(name: "size", value: "80"),
            URLQueryItem(name: "sort", value: "date,asc"),
            URLQueryItem(name: "locale", value: "*")
        ]
        guard let url = c?.url else { return }
        var peticion = URLRequest(url: url)
        peticion.timeoutInterval = 20
        estados[e.id] = .cargando

        guard let resultado = try? await URLSession.shared.data(for: peticion),
              let http = resultado.1 as? HTTPURLResponse else {
            estados[e.id] = .fallo("No hay conexión o Ticketmaster no contesta.")
            return
        }
        let datos = resultado.0
        if http.statusCode == 401 || http.statusCode == 403 {
            estados[e.id] = .claveNoValida
            return
        }
        guard http.statusCode == 200 else {
            estados[e.id] = .fallo(http.statusCode == 429
                                   ? "Demasiadas consultas seguidas: probad dentro de un momento."
                                   : "Ticketmaster ha contestado con un error (\(http.statusCode)).")
            return
        }
        eventos[e.id] = Self.leer(datos)
        estados[e.id] = .listo
        consultado[e.id] = (firma: firma, fecha: Date())
    }

    /// Comprueba una clave con una búsqueda mínima (para Ajustes).
    static func probar(clave: String) async -> Prueba {
        var c = URLComponents(string: "https://app.ticketmaster.com/discovery/v2/events.json")
        c?.queryItems = [URLQueryItem(name: "apikey", value: clave.recortado), URLQueryItem(name: "size", value: "1")]
        guard let url = c?.url else { return .fallo("No se pudo preparar la consulta.") }
        var peticion = URLRequest(url: url)
        peticion.timeoutInterval = 15
        guard let resultado = try? await URLSession.shared.data(for: peticion),
              let http = resultado.1 as? HTTPURLResponse else {
            return .fallo("No hay conexión.")
        }
        switch http.statusCode {
        case 200: return .buena
        case 401, 403: return .claveNoValida
        default: return .fallo("Ticketmaster ha contestado con un error (\(http.statusCode)).")
        }
    }

    // MARK: Lectura

    private static func leer(_ datos: Data) -> [EventoDestino] {
        guard let json = (try? JSONSerialization.jsonObject(with: datos)) as? [String: Any],
              let embebido = json["_embedded"] as? [String: Any],
              let lista = embebido["events"] as? [[String: Any]] else { return [] }
        var resultado: [EventoDestino] = []
        for ev in lista {
            guard let id = ev["id"] as? String, let nombre = ev["name"] as? String else { continue }
            let fechas = ev["dates"] as? [String: Any]
            let inicio = fechas?["start"] as? [String: Any]
            let dia = (inicio?["localDate"] as? String) ?? ""
            guard !dia.isEmpty else { continue }
            let horaCompleta = (inicio?["localTime"] as? String) ?? ""
            let hora = horaCompleta.count >= 5 ? String(horaCompleta.prefix(5)) : ""
            let estado = ((fechas?["status"] as? [String: Any])?["code"] as? String) ?? ""
            let clasificacion = (ev["classifications"] as? [[String: Any]])?.first
            let segmento = ((clasificacion?["segment"] as? [String: Any])?["name"] as? String) ?? ""
            let genero = ((clasificacion?["genre"] as? [String: Any])?["name"] as? String) ?? ""
            let recintoDatos = ((ev["_embedded"] as? [String: Any])?["venues"] as? [[String: Any]])?.first
            let recinto = (recintoDatos?["name"] as? String) ?? ""
            let ubicacion = recintoDatos?["location"] as? [String: Any]
            let lat = (ubicacion?["latitude"] as? String).flatMap { Double($0) }
            let lon = (ubicacion?["longitude"] as? String).flatMap { Double($0) }
            let precio = (ev["priceRanges"] as? [[String: Any]])?.first
            // La imagen más pequeña de proporción 16:9 (para la miniatura).
            let imagenes = (ev["images"] as? [[String: Any]]) ?? []
            let pequena = imagenes
                .filter { ($0["ratio"] as? String) == "16_9" }
                .min { (($0["width"] as? Int) ?? 9999) < (($1["width"] as? Int) ?? 9999) }
            let imagen = pequena?["url"] as? String
            resultado.append(EventoDestino(
                id: id,
                nombre: nombre,
                dia: dia,
                hora: hora,
                segmento: segmento,
                genero: genero == "Undefined" ? "" : genero,
                recinto: recinto,
                latitud: lat,
                longitud: lon,
                enlace: (ev["url"] as? String).flatMap { URL(string: $0) },
                imagen: imagen.flatMap { URL(string: $0) },
                precioDesde: precio?["min"] as? Double,
                moneda: (precio?["currency"] as? String) ?? "EUR",
                estado: estado
            ))
        }
        return resultado
    }

    /// Geohash de un punto (9 caracteres, unos 5 m): lo que pide Ticketmaster como «geoPoint».
    nonisolated static func geohash(lat: Double, lon: Double, precision: Int = 9) -> String {
        let base32 = Array("0123456789bcdefghjkmnpqrstuvwxyz")
        var rangoLat = (-90.0, 90.0)
        var rangoLon = (-180.0, 180.0)
        var hash = ""
        var bit = 0
        var caracter = 0
        var esLongitud = true
        while hash.count < precision {
            if esLongitud {
                let medio = (rangoLon.0 + rangoLon.1) / 2
                if lon > medio {
                    caracter |= (1 << (4 - bit))
                    rangoLon.0 = medio
                } else {
                    rangoLon.1 = medio
                }
            } else {
                let medio = (rangoLat.0 + rangoLat.1) / 2
                if lat > medio {
                    caracter |= (1 << (4 - bit))
                    rangoLat.0 = medio
                } else {
                    rangoLat.1 = medio
                }
            }
            esLongitud.toggle()
            if bit < 4 {
                bit += 1
            } else {
                hash.append(base32[caracter])
                bit = 0
                caracter = 0
            }
        }
        return hash
    }
}

// ============================================================================
// SECCIÓN DE LA PESTAÑA LISTA
// ============================================================================

struct SeccionEventosDestino: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @ObservedObject private var servicio = ServicioEventos.compartido
    let escapada: Escapada

    @State private var abierta = false

    var body: some View {
        if !escapada.yaVivida && escapada.latitud != nil {
            let lista = servicio.eventos[escapada.id] ?? []
            Section {
                DisclosureGroup(isExpanded: $abierta) {
                    contenido(lista)
                } label: {
                    HStack(spacing: 10) {
                        Text("🎫")
                            .font(.title2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Qué pasa allí esos días")
                                .font(.subheadline.weight(.semibold))
                            Text(almacen.claveEventos.isEmpty
                                 ? "Conciertos, partidos y espectáculos · falta la clave"
                                 : (lista.isEmpty ? "Conciertos, partidos y espectáculos · Ticketmaster" : "\(lista.count) \(lista.count == 1 ? "evento" : "eventos") en vuestras fechas"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            } footer: {
                if abierta && !lista.isEmpty {
                    Text("De Ticketmaster: hasta 25 km del destino. Puede que no estén todos (fiestas, ferias o exposiciones suelen faltar).")
                }
            }
            .task(id: "\(escapada.id)|\(almacen.claveEventos)") {
                await servicio.cargar(escapada, clave: almacen.claveEventos)
            }
        }
    }

    @ViewBuilder
    private func contenido(_ lista: [EventoDestino]) -> some View {
        if almacen.claveEventos.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Para ver conciertos, partidos y espectáculos de vuestras fechas hace falta una clave gratuita de Ticketmaster (se pega una vez y sirve para los dos).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                NavigationLink {
                    ClaveEventosView()
                } label: {
                    Label("Añadir la clave gratuita", systemImage: "key.fill")
                        .font(.subheadline)
                }
            }
        } else {
            switch servicio.estados[escapada.id] {
            case .cargando?:
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Buscando eventos…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            case .claveNoValida?:
                Text("Ticketmaster no acepta la clave guardada. Revisadla en Ajustes › Conciertos y eventos.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            case .fallo(let texto)?:
                VStack(alignment: .leading, spacing: 4) {
                    Text(texto)
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Button("Buscar otra vez") {
                        Task { await servicio.cargar(escapada, clave: almacen.claveEventos, forzar: true) }
                    }
                    .font(.caption.bold())
                    .buttonStyle(.borderless)
                }
            default:
                if lista.isEmpty {
                    Text("No hay nada en Ticketmaster para esas fechas cerca de \(RegalosTipicos.lugar(escapada)).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(diasConEventos(lista), id: \.self) { dia in
                        Text(textoDia(dia))
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        ForEach(lista.filter { $0.dia == dia }) { ev in
                            fila(ev)
                        }
                    }
                }
            }
        }
    }

    private func diasConEventos(_ lista: [EventoDestino]) -> [String] {
        var dias: [String] = []
        for ev in lista where !dias.contains(ev.dia) { dias.append(ev.dia) }
        return dias
    }

    /// "Sáb 5 dic · día 2"
    private func textoDia(_ dia: String) -> String {
        guard let f = lista(dia: dia).first?.fecha else { return dia }
        let texto = f.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)).capitalized
        if let n = escapada.diaDelViaje(para: f) { return "\(texto) · día \(n)" }
        return texto
    }

    private func lista(dia: String) -> [EventoDestino] {
        (servicio.eventos[escapada.id] ?? []).filter { $0.dia == dia }
    }

    private func fila(_ ev: EventoDestino) -> some View {
        let enIdeas = almacen.ideasDe(escapada.id).contains { $0.enlace == ev.enlace?.absoluteString || HorarioOSM.normalizar($0.texto).contains(HorarioOSM.normalizar(ev.nombre)) }
        return HStack(alignment: .top, spacing: 10) {
            AsyncImage(url: ev.imagen) { imagen in
                imagen.resizable().scaledToFill()
            } placeholder: {
                Text(ev.emoji)
                    .font(.title2)
            }
            .frame(width: 64, height: 40)
            .background(Color(uiColor: .tertiarySystemFill))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(ev.nombre)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Text([ev.emoji + " " + (ev.genero.isEmpty ? ev.categoria : ev.genero), ev.hora, ev.recinto]
                        .filter { !$0.isEmpty }
                        .joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if let estado = ev.textoEstado {
                    Text(estado)
                        .font(.caption.bold())
                        .foregroundStyle(.red)
                } else if let precio = ev.precioDesde, precio > 0 {
                    Text("Desde \(precio.formatoDivisa(ev.moneda))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    if let url = ev.enlace {
                        BotonEnlace(titulo: "Entradas", url: url, icono: "ticket")
                    }
                    Button {
                        guardarIdea(ev)
                    } label: {
                        Label(enIdeas ? "En ideas" : "A ideas", systemImage: enIdeas ? "checkmark" : "lightbulb")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(enIdeas)
                    MenuAlPlan(escapada: escapada, texto: "\(ev.emoji) \(ev.nombre)",
                               enlaceExtra: ev.enlace?.absoluteString ?? "",
                               latitud: ev.latitud, longitud: ev.longitud, direccion: ev.recinto)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func guardarIdea(_ ev: EventoDestino) {
        var idea = Idea()
        idea.escapadaId = escapada.id
        let cuando = [ev.fecha.map { $0.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) } ?? "", ev.hora]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        idea.texto = "\(ev.emoji) \(ev.nombre)\(cuando.isEmpty ? "" : " (\(cuando))")"
        idea.autorId = sesion.miId
        idea.latitud = ev.latitud
        idea.longitud = ev.longitud
        idea.direccion = ev.recinto
        if let url = ev.enlace {
            idea.enlace = url.absoluteString
            idea.fuente = FuenteEnlace.web.rawValue
        }
        almacen.guardar(idea, en: .ideas)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

// ============================================================================
// AJUSTES › CONCIERTOS Y EVENTOS (la clave gratuita de Ticketmaster)
// ============================================================================

struct ClaveEventosView: View {
    @Environment(Almacen.self) var almacen

    @State private var clave = ""
    @State private var probando = false
    @State private var resultado = ""
    @State private var resultadoBueno = false

    var body: some View {
        Form {
            Section {
                Text("1. Abre la web de abajo y crea una cuenta gratis de desarrollador en Ticketmaster (con tu email).")
                Text("2. En «My Apps» verás una app ya creada con su «Consumer Key».")
                Text("3. Copia esa clave y pégala aquí.")
                if let url = URL(string: "https://developer.ticketmaster.com/") {
                    Link(destination: url) {
                        Label("Abrir Ticketmaster Developer", systemImage: "safari")
                    }
                }
            } header: {
                Text("Cómo conseguir la clave")
            } footer: {
                Text("Es gratis (hasta 5.000 consultas al día) y no pide tarjeta. Si en algún momento te la pidiera, no sigas.")
            }

            Section {
                SecureField("Pega aquí la clave", text: $clave)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button {
                    Task { await probarYGuardar() }
                } label: {
                    HStack {
                        Text(probando ? "Comprobando…" : "Comprobar y guardar")
                        Spacer()
                        if probando { ProgressView() }
                    }
                }
                .disabled(clave.recortado.isEmpty || probando)

                if !resultado.isEmpty {
                    Text(resultado)
                        .font(.caption)
                        .foregroundStyle(resultadoBueno ? Color.green : Color.orange)
                }

                if !almacen.claveEventos.isEmpty {
                    Button(role: .destructive) {
                        almacen.guardarClaveEventos("")
                        clave = ""
                        resultadoBueno = true
                        resultado = "Clave quitada."
                    } label: {
                        Text("Quitar la clave")
                    }
                }
            } header: {
                Text("Tu clave")
            } footer: {
                Text("Se guarda en vuestro espacio, así funciona en los dos iPhones. Al buscar solo se envían la zona del destino y las fechas del viaje.")
            }
        }
        .navigationTitle("Conciertos y eventos")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if clave.isEmpty { clave = almacen.claveEventos }
        }
    }

    private func probarYGuardar() async {
        probando = true
        resultado = ""
        let prueba = await ServicioEventos.probar(clave: clave)
        probando = false
        switch prueba {
        case .buena:
            almacen.guardarClaveEventos(clave)
            resultadoBueno = true
            resultado = "✅ Clave guardada. En la pestaña Lista de cada viaje veréis «Qué pasa allí esos días»."
        case .claveNoValida:
            resultadoBueno = false
            resultado = "Esa clave no funciona: revisa que sea la «Consumer Key» y que esté bien copiada."
        case .fallo(let texto):
            resultadoBueno = false
            resultado = texto + " Prueba otra vez en un rato."
        }
    }
}

/// Sección de Ajustes para activar los eventos del destino.
struct SeccionClaveEventos: View {
    @Environment(Almacen.self) var almacen

    var body: some View {
        Section {
            NavigationLink {
                ClaveEventosView()
            } label: {
                HStack {
                    Label("Conciertos y eventos", systemImage: "music.mic")
                    Spacer()
                    Text(almacen.claveEventos.isEmpty ? "Sin activar" : "Activados")
                        .foregroundStyle(.secondary)
                }
            }
        } footer: {
            Text("Con una clave gratuita de Ticketmaster, en la pestaña Lista de cada viaje salen los conciertos, partidos y espectáculos de esos días.")
        }
    }
}
