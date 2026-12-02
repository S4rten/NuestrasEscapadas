import SwiftUI
import UIKit
import MapKit
import CoreLocation

// ============================================================================
// PARADAS POR EL CAMINO (menú ⋯ de la escapada y Reservas › Coche de alquiler):
// si vais en coche, la app traza la ruta con Apple Maps y, cada 40-60 km, busca
// en Wikipedia los sitios con más historia cerca de la carretera: pueblos con
// encanto, castillos, monasterios, miradores, cascadas… Cada parada se puede
// guardar en las ideas, pasar a un día del Plan o abrir en el mapa.
// La dirección de salida (vuestra casa, por ejemplo) se guarda solo en este iPhone.
// ============================================================================

struct ParadaCamino: Identifiable, Equatable {
    let id: String
    let nombre: String
    let descripcion: String
    let resumen: String
    let emoji: String
    let latitud: Double
    let longitud: Double
    let kmDesdeSalida: Double
    let desvioKm: Double
    let foto: URL?
    let enlace: URL?
    let puntos: Double
}

/// Dirección de salida guardada en este iPhone.
struct SalidaGuardada: Codable, Equatable {
    var nombre: String
    var latitud: Double
    var longitud: Double
}

@MainActor
final class BuscadorParadas: ObservableObject {
    @Published private(set) var paradas: [ParadaCamino] = []
    @Published private(set) var buscando = false
    @Published private(set) var hechos = 0
    @Published private(set) var total = 0
    @Published private(set) var resumenRuta = ""
    @Published private(set) var aviso: String? = nil
    /// Cada búsqueda tiene su número: si empieza otra, la anterior ya no cambia nada.
    private var busquedaActual = 0

    func buscar(desde a: CLLocationCoordinate2D, hasta b: CLLocationCoordinate2D, destino: String) async {
        busquedaActual += 1
        let esta = busquedaActual
        buscando = true
        defer { if esta == busquedaActual { buscando = false } }
        paradas = []
        aviso = nil
        resumenRuta = ""
        hechos = 0
        total = 0

        // 1) La ruta en coche.
        let peticion = MKDirections.Request()
        peticion.source = MKMapItem(placemark: MKPlacemark(coordinate: a))
        peticion.destination = MKMapItem(placemark: MKPlacemark(coordinate: b))
        peticion.transportType = .automobile
        guard let ruta = try? await MKDirections(request: peticion).calculate().routes.first else {
            if esta == busquedaActual { aviso = "Apple Maps no ha encontrado una ruta en coche (o no hay conexión)." }
            return
        }
        guard esta == busquedaActual else { return }
        let km = ruta.distance / 1000
        resumenRuta = "\(Int(km.rounded())) km · \(textoDuracion(Int(ruta.expectedTravelTime / 60))) sin paradas"
        if ruta.distance < 30_000 {
            aviso = "Está muy cerca: no hace falta parar por el camino."
            return
        }

        // 2) Puntos de la ruta cada 40 km (60 km en viajes largos), sin el principio ni el final.
        let n = ruta.polyline.pointCount
        let puntosRuta = ruta.polyline.points()
        var coords: [CLLocationCoordinate2D] = []
        coords.reserveCapacity(n)
        for i in 0..<n { coords.append(puntosRuta[i].coordinate) }
        let paso: Double = ruta.distance > 600_000 ? 60_000 : 40_000
        let margen = min(25_000, ruta.distance * 0.12)
        var muestras: [(punto: CLLocationCoordinate2D, km: Double)] = []
        var acumulado: Double = 0
        var siguiente = margen
        if coords.count > 1 {
            for i in 1..<coords.count {
                acumulado += metrosEntre(coords[i - 1], coords[i])
                if acumulado >= siguiente && acumulado <= ruta.distance - margen {
                    muestras.append((punto: coords[i], km: acumulado / 1000))
                    siguiente += paso
                }
            }
        }
        if muestras.isEmpty, let medio = coords.dropFirst(coords.count / 2).first {
            muestras.append((punto: medio, km: km / 2))
        }
        muestras = Array(muestras.prefix(14))
        total = muestras.count

        // 3) Lo mejor de Wikipedia cerca de cada punto (uno detrás de otro, sin saturar).
        var encontradas: [ParadaCamino] = []
        var fallidos = 0
        for m in muestras {
            let respuesta = await sitiosWikipedia(cerca: m.punto, km: m.km, destino: destino)
            guard esta == busquedaActual else { return }
            hechos += 1
            guard let cerca = respuesta else {
                fallidos += 1
                continue
            }
            // La mejor de cada tramo y, si está en otro sitio (a más de 2 km), la segunda.
            let ordenadas = cerca.sorted { $0.puntos > $1.puntos }
                .filter { p in !encontradas.contains(where: { $0.id == p.id || $0.nombre == p.nombre }) }
            if let primera = ordenadas.first {
                encontradas.append(primera)
                let otroSitio = ordenadas.dropFirst().first { p in
                    metrosEntre(CLLocationCoordinate2D(latitude: p.latitud, longitude: p.longitud),
                                CLLocationCoordinate2D(latitude: primera.latitud, longitude: primera.longitud)) > 2_000
                }
                if let segunda = otroSitio { encontradas.append(segunda) }
            }
            paradas = encontradas.sorted { $0.kmDesdeSalida < $1.kmDesdeSalida }
        }
        if encontradas.isEmpty {
            aviso = fallidos > 0
                ? "Wikipedia no contesta ahora (está muy ocupada o no hay conexión). Probad otra vez en un rato."
                : "No he encontrado sitios destacados cerca de la ruta."
        } else if fallidos > 0 {
            aviso = "En \(fallidos) \(fallidos == 1 ? "tramo" : "tramos") Wikipedia no ha contestado: si buscáis otra vez, pueden salir más paradas."
        }
    }

    // MARK: Wikipedia

    private static let fuera = [
        "estacion", "autovia", "autopista", "carretera", "area de servicio", "poligono", "hospital",
        "colegio", "instituto", "universidad", "aeropuerto", "aerodromo", "central nuclear", "central termica",
        "subestacion", "linea ", "comarca", "provincia", "partido judicial", "mancomunidad", "diocesis",
        "lista de", "batalla", "historia de", "elecciones", "club ", "equipo", "empresa", "fabrica",
        "circunscripcion", "distrito", "barrio", "urbanizacion", "rio ", "arroyo", "canal de", "tunel"
    ]

    private static let destacados: [(palabras: [String], puntos: Double, emoji: String)] = [
        (["castillo", "fortaleza", "alcazar", "alcazaba", "muralla", "torre del homenaje"], 26, "🏰"),
        (["conjunto historico", "casco historico", "villa medieval", "patrimonio de la humanidad", "pueblos mas bonitos", "bien de interes cultural"], 26, "🏘️"),
        (["monasterio", "abadia", "catedral", "colegiata", "santuario", "basilica"], 22, "⛪️"),
        (["mirador", "cascada", "salto de agua", "garganta", "desfiladero", "canon", "parque natural", "parque nacional", "lago", "laguna", "cueva", "gruta", "nacimiento del"], 22, "🏞️"),
        (["puente romano", "acueducto", "yacimiento", "ruinas", "romano", "romana", "dolmen", "castro"], 18, "🏛️"),
        (["playa", "cala"], 12, "🏖️"),
        (["museo"], 8, "🖼️"),
        (["ermita", "iglesia"], 5, "⛪️"),
        (["municipio", "localidad", "pueblo", "villa ", "aldea"], 6, "🏘️")
    ]

    /// Sitios de Wikipedia cerca de un punto de la ruta. nil = Wikipedia no ha contestado
    /// (a veces dice que está demasiado ocupada: se reintenta dos veces).
    private func sitiosWikipedia(cerca c: CLLocationCoordinate2D, km: Double, destino: String) async -> [ParadaCamino]? {
        var comps = URLComponents(string: "https://es.wikipedia.org/w/api.php")
        comps?.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "formatversion", value: "2"),
            URLQueryItem(name: "generator", value: "geosearch"),
            URLQueryItem(name: "ggscoord", value: String(format: "%.6f|%.6f", c.latitude, c.longitude)),
            URLQueryItem(name: "ggsradius", value: "9000"),
            URLQueryItem(name: "ggslimit", value: "25"),
            URLQueryItem(name: "prop", value: "coordinates|pageimages|description|extracts|info"),
            URLQueryItem(name: "exintro", value: "1"),
            URLQueryItem(name: "explaintext", value: "1"),
            URLQueryItem(name: "exsentences", value: "2"),
            URLQueryItem(name: "exlimit", value: "20"),
            URLQueryItem(name: "piprop", value: "thumbnail"),
            URLQueryItem(name: "pithumbsize", value: "200"),
            URLQueryItem(name: "pilimit", value: "25"),
            URLQueryItem(name: "colimit", value: "25")
        ]
        guard let url = comps?.url else { return [] }
        var peticion = URLRequest(url: url)
        peticion.timeoutInterval = 12
        peticion.setValue("NuestrasEscapadas/1.0 (app privada para iOS)", forHTTPHeaderField: "User-Agent")

        var contestado: [String: Any]? = nil
        for intento in 0..<3 {
            if intento > 0 { try? await Task.sleep(nanoseconds: UInt64(intento) * 1_500_000_000) }
            if let respuesta = try? await URLSession.shared.data(for: peticion),
               let leido = (try? JSONSerialization.jsonObject(with: respuesta.0)) as? [String: Any],
               leido["error"] == nil {
                contestado = leido
                break
            }
        }
        guard let json = contestado else { return nil }
        // Sin "query": no hay nada con artículo cerca de ese punto.
        guard let consulta = json["query"] as? [String: Any],
              let paginas = consulta["pages"] as? [[String: Any]] else { return [] }

        let ciudadDestino = HorarioOSM.normalizar(destino.split(separator: ",").first.map(String.init) ?? destino)
        var lista: [ParadaCamino] = []
        for pagina in paginas {
            guard let titulo = pagina["title"] as? String,
                  let coordenadas = (pagina["coordinates"] as? [[String: Any]])?.first,
                  let lat = coordenadas["lat"] as? Double,
                  let lon = coordenadas["lon"] as? Double else { continue }
            let descripcion = (pagina["description"] as? String) ?? ""
            let resumen = ((pagina["extract"] as? String) ?? "").recortado
            // Qué es (título y descripción corta): para descartar estaciones, carreteras, ríos…
            let cabecera = " " + HorarioOSM.normalizar(titulo + " " + descripcion) + " "
            // Con el principio del artículo: para ver lo especial que es.
            let texto = cabecera + HorarioOSM.normalizar(String(resumen.prefix(300))) + " "
            if HorarioOSM.normalizar(titulo) == ciudadDestino { continue }
            if Self.fuera.contains(where: { cabecera.contains($0) }) { continue }

            // Lo conocido que es (el tamaño del artículo) y lo bonito que suena.
            let largo = Double((pagina["length"] as? Int) ?? 1500)
            var puntos = log(max(1000, largo)) * 10
            var emoji = "📍"
            var mejorExtra: Double = 0
            for fila in Self.destacados where fila.palabras.contains(where: { texto.contains($0) }) {
                if fila.puntos > mejorExtra {
                    mejorExtra = fila.puntos
                    emoji = fila.emoji
                }
            }
            puntos += mejorExtra
            // Que no haga falta desviarse mucho.
            let distancia = metrosEntre(c, CLLocationCoordinate2D(latitude: lat, longitude: lon)) / 1000
            puntos -= distancia * 2
            // Artículos pequeños sin nada especial: no merecen la parada.
            if mejorExtra < 8 && largo < 6000 { continue }

            let idPagina = (pagina["pageid"] as? Int) ?? 0
            var foto: URL? = nil
            if let miniatura = pagina["thumbnail"] as? [String: Any], let fuente = miniatura["source"] as? String {
                foto = URL(string: fuente)
            }
            lista.append(ParadaCamino(
                id: "wiki-\(idPagina)",
                nombre: titulo,
                descripcion: descripcion,
                resumen: resumen.isEmpty ? descripcion : resumen,
                emoji: emoji,
                latitud: lat,
                longitud: lon,
                kmDesdeSalida: km,
                desvioKm: distancia * 1.3,
                foto: foto,
                enlace: URL(string: "https://es.m.wikipedia.org/?curid=\(idPagina)"),
                puntos: puntos
            ))
        }
        return lista
    }
}

// ============================================================================
// VENTANA
// ============================================================================

struct ParadasCaminoView: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var dismiss
    @StateObject private var buscador = BuscadorParadas()
    @StateObject private var direcciones = BuscadorLugares()

    let escapada: Escapada

    @AppStorage("escapadas_paradas_salida_v1") private var salidaTexto = ""   // SalidaGuardada en JSON
    @State private var desdeUbicacion = true
    @State private var vuelta = false
    @State private var busqueda = ""
    @State private var cambiandoDireccion = false
    @State private var aviso: String? = nil

    private var salida: SalidaGuardada? {
        guard let datos = salidaTexto.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(SalidaGuardada.self, from: datos)
    }

    private var destinoCoordenada: CLLocationCoordinate2D? {
        guard let lat = escapada.latitud, let lon = escapada.longitud else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private var lugarDestino: String {
        RegalosTipicos.lugar(escapada)
    }

    var body: some View {
        NavigationStack {
            List {
                seccionRuta

                if let aviso = aviso ?? buscador.aviso {
                    Section {
                        Text(aviso)
                            .font(.caption)
                            .foregroundStyle(Tema.ambar)
                    }
                }

                if buscador.buscando || !buscador.paradas.isEmpty || !buscador.resumenRuta.isEmpty {
                    Section {
                        if buscador.buscando {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text(buscador.total > 0
                                     ? "Mirando la ruta… (\(buscador.hechos) de \(buscador.total) tramos)"
                                     : "Trazando la ruta…")
                                    .font(.caption)
                                    .foregroundStyle(Tema.tintaSuave)
                            }
                        }
                        ForEach(buscador.paradas) { p in
                            fila(p)
                        }
                    } header: {
                        CabeceraSeccion(titulo: buscador.resumenRuta.isEmpty ? "Paradas" : "Ruta: \(buscador.resumenRuta)")
                    } footer: {
                        if !buscador.paradas.isEmpty {
                            Text("Sitios con artículo en Wikipedia cerca de la carretera, en el orden del camino. El desvío es aproximado (ida y vuelta a la ruta).")
                        }
                    }
                }
            }
            .fondoPapel()
            .navigationTitle("Paradas por el camino")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .onAppear {
                if salida != nil { desdeUbicacion = false }
            }
        }
    }

    // MARK: Ruta

    @ViewBuilder
    private var seccionRuta: some View {
        Section {
            Picker("Sentido", selection: $vuelta) {
                Text("A la ida").tag(false)
                Text("A la vuelta").tag(true)
            }
            .pickerStyle(.segmented)

            Picker(vuelta ? "Volvéis a" : "Salís de", selection: $desdeUbicacion) {
                Text("Donde estoy ahora").tag(true)
                Text(salida?.nombre ?? "Otra dirección").tag(false)
            }

            if !desdeUbicacion {
                if let s = salida, !cambiandoDireccion {
                    HStack {
                        Label(s.nombre, systemImage: "house.fill")
                            .font(.subheadline)
                        Spacer()
                        Button("Cambiar") { cambiandoDireccion = true }
                            .font(.caption)
                            .buttonStyle(.borderless)
                    }
                } else {
                    TextField("Busca la dirección (ej: vuestra casa)", text: $busqueda)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .onChange(of: busqueda) { _, nuevo in direcciones.buscar(nuevo) }
                    ForEach(Array(direcciones.sugerencias.prefix(5)), id: \.self) { s in
                        Button {
                            elegir(s)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.title)
                                    .foregroundStyle(.primary)
                                if !s.subtitle.isEmpty {
                                    Text(s.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(Tema.tintaSuave)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }

            Button {
                Task { await buscarParadas() }
            } label: {
                HStack {
                    Label("Buscar paradas", systemImage: "signpost.right")
                        .font(.subheadline.bold())
                    Spacer()
                    if buscador.buscando { ProgressView() }
                }
            }
            .disabled(buscador.buscando || destinoCoordenada == nil || (!desdeUbicacion && salida == nil))
        } header: {
            Text("Ruta en coche")
        } footer: {
            if destinoCoordenada == nil {
                Text("El destino no está situado en el mapa: editad la escapada y elegid el destino de la lista.")
            } else {
                Text(vuelta
                     ? "De \(lugarDestino) a \(desdeUbicacion ? "donde estás ahora" : (salida?.nombre ?? "la dirección elegida"))."
                     : "De \(desdeUbicacion ? "donde estás ahora" : (salida?.nombre ?? "la dirección elegida")) a \(lugarDestino). La dirección se guarda solo en este iPhone.")
            }
        }
    }

    private func elegir(_ sugerencia: MKLocalSearchCompletion) {
        Task {
            guard let lugar = await BuscadorLugares.resolver(sugerencia) else { return }
            let nueva = SalidaGuardada(nombre: lugar.nombre, latitud: lugar.latitud, longitud: lugar.longitud)
            if let datos = try? JSONEncoder().encode(nueva), let texto = String(data: datos, encoding: .utf8) {
                salidaTexto = texto
            }
            busqueda = ""
            cambiandoDireccion = false
        }
    }

    private func buscarParadas() async {
        aviso = nil
        guard let destino = destinoCoordenada else { return }
        var origen: CLLocationCoordinate2D? = nil
        if desdeUbicacion {
            if let l = await UbicacionActual.compartida.posicion() {
                origen = l.coordinate
            } else {
                aviso = UbicacionActual.compartida.denegada
                    ? "Sin permiso de ubicación: elegid «Otra dirección» o dadlo en Ajustes › Escapadas › Ubicación."
                    : "No se ha podido saber dónde estás: elegid «Otra dirección»."
                return
            }
        } else if let s = salida {
            origen = CLLocationCoordinate2D(latitude: s.latitud, longitude: s.longitud)
        }
        guard let casa = origen else { return }
        if vuelta {
            await buscador.buscar(desde: destino, hasta: casa, destino: escapada.destino)
        } else {
            await buscador.buscar(desde: casa, hasta: destino, destino: escapada.destino)
        }
    }

    // MARK: Fila

    private func fila(_ p: ParadaCamino) -> some View {
        let enIdeas = almacen.ideasDe(escapada.id).contains { idea in
            if let lat = idea.latitud, let lon = idea.longitud,
               metrosEntre(CLLocationCoordinate2D(latitude: lat, longitude: lon), CLLocationCoordinate2D(latitude: p.latitud, longitude: p.longitud)) < 60 {
                return true
            }
            return HorarioOSM.normalizar(idea.texto).contains(HorarioOSM.normalizar(p.nombre))
        }
        return HStack(alignment: .top, spacing: 10) {
            AsyncImage(url: p.foto) { imagen in
                imagen.resizable().scaledToFill()
            } placeholder: {
                Text(p.emoji)
                    .font(.title)
            }
            .frame(width: 56, height: 56)
            .background(Tema.caja)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text("\(p.emoji) \(p.nombre)")
                    .font(.titular(.subheadline))
                    .foregroundStyle(Tema.tinta)
                Text("Hacia el km \(Int(p.kmDesdeSalida.rounded())) · desvío de unos \(max(1, Int((p.desvioKm * 2).rounded()))) km")
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
                if !p.resumen.isEmpty {
                    Text(p.resumen)
                        .font(.caption)
                        .lineLimit(3)
                }
                HStack(spacing: 8) {
                    BotonComoLlegar(lugar: LugarMapa(nombre: p.nombre, latitud: p.latitud, longitud: p.longitud), titulo: "Ir")
                    Button {
                        guardarIdea(p)
                    } label: {
                        Label(enIdeas ? "En ideas" : "A ideas", systemImage: enIdeas ? "checkmark" : "lightbulb")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(enIdeas)
                    MenuAlPlan(escapada: escapada, texto: "🚗 \(p.nombre)",
                               latitud: p.latitud, longitud: p.longitud, direccion: p.descripcion)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func guardarIdea(_ p: ParadaCamino) {
        var idea = Idea()
        idea.escapadaId = escapada.id
        idea.texto = "🚗 Parada: \(p.nombre)"
        idea.autorId = sesion.miId
        idea.latitud = p.latitud
        idea.longitud = p.longitud
        idea.direccion = p.descripcion
        if let url = p.enlace {
            idea.enlace = url.absoluteString
            idea.fuente = FuenteEnlace.web.rawValue
        }
        almacen.guardar(idea, en: .ideas)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
