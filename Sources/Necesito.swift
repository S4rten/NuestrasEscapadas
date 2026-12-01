import SwiftUI
import MapKit
import CoreLocation

// ============================================================================
// «NECESITO…» (pestaña Plan, el día de hoy, y menú ⋯): lo más cercano de lo que
// hace falta en ese momento: un baño, una farmacia, un cajero, un supermercado
// o una consigna para dejar las maletas.
//  · Desde donde estáis (o, sin ubicación, desde el centro del destino).
//  · Apple Maps para farmacias, cajeros, supermercados y consignas; los baños
//    públicos, además, de OpenStreetMap (Apple Maps casi no los tiene).
//  · Cada sitio con «Ir» (Apple Maps o Google Maps) y, si lo tiene, teléfono.
// ============================================================================

enum CosaNecesaria: String, CaseIterable, Identifiable {
    case bano, farmacia, cajero, supermercado, consigna

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .bano: return "Baño"
        case .farmacia: return "Farmacia"
        case .cajero: return "Cajero"
        case .supermercado: return "Supermercado"
        case .consigna: return "Consigna"
        }
    }

    var corto: String {
        switch self {
        case .supermercado: return "Súper"
        default: return nombre
        }
    }

    var emoji: String {
        switch self {
        case .bano: return "🚻"
        case .farmacia: return "💊"
        case .cajero: return "🏧"
        case .supermercado: return "🛒"
        case .consigna: return "🧳"
        }
    }
}

struct SitioNecesario: Identifiable {
    let id: String
    let nombre: String
    let latitud: Double
    let longitud: Double
    var metros: Double = 0
    var direccion: String = ""
    var telefono: String = ""
    var detalle: String = ""                // "gratis", "de pago", "solo clientes"…

    var coordenada: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitud, longitude: longitud)
    }

    /// "🚶 4 min · 320 m" (andando; las calles alargan ~30 % la línea recta).
    var textoDistancia: String {
        let minutos = max(1, Int((metros * 1.3 / 80).rounded()))
        let distancia = metros >= 1000
            ? String(format: "%.1f km", metros / 1000).replacingOccurrences(of: ".", with: ",")
            : "\(Int((metros / 10).rounded() * 10)) m"
        return "🚶 \(minutos) min · \(distancia)"
    }
}

@MainActor
final class BuscadorNecesario: ObservableObject {
    @Published private(set) var sitios: [SitioNecesario] = []
    @Published private(set) var buscando = false
    @Published private(set) var aviso: String? = nil
    /// Cada búsqueda tiene su número: si empieza otra, la anterior ya no cambia nada.
    private var busquedaActual = 0

    func buscar(_ cosa: CosaNecesaria, escapada e: Escapada) async {
        busquedaActual += 1
        let esta = busquedaActual
        buscando = true
        defer { if esta == busquedaActual { buscando = false } }
        aviso = nil
        sitios = []

        // Desde dónde: donde estáis (o el centro del destino).
        var centro: CLLocationCoordinate2D? = nil
        if let l = await UbicacionActual.compartida.posicion() {
            centro = l.coordinate
        } else if let lat = e.latitud, let lon = e.longitud {
            centro = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            aviso = UbicacionActual.compartida.denegada
                ? "Sin permiso de ubicación: se busca desde el centro de \(RegalosTipicos.lugar(e)). Podéis darlo en Ajustes › Escapadas › Ubicación."
                : "No se ha podido saber dónde estáis: se busca desde el centro de \(RegalosTipicos.lugar(e))."
        }
        guard esta == busquedaActual else { return }
        guard let c = centro else {
            aviso = "No sé dónde buscar: no se sabe dónde estáis y el destino no está situado en el mapa."
            return
        }

        var lista: [SitioNecesario] = []
        switch cosa {
        case .bano:
            lista += await banosPublicos(c)
            lista += await apple(c, categorias: [.restroom], radio: 1_000)
        case .farmacia:
            lista += await apple(c, categorias: [.pharmacy], radio: 1_500)
        case .cajero:
            lista += await apple(c, categorias: [.atm, .bank], radio: 1_000)
        case .supermercado:
            lista += await apple(c, categorias: [.foodMarket], radio: 1_200)
        case .consigna:
            lista += await porTexto(c, consultas: ["consigna de equipaje", "luggage storage", "left luggage"], radio: 3_000)
        }
        guard esta == busquedaActual else { return }

        // Sin repetir (Apple Maps y OpenStreetMap a veces tienen el mismo) y por cercanía.
        var unicos: [SitioNecesario] = []
        for s in lista.sorted(by: { $0.metros < $1.metros }) {
            let repetido = unicos.contains { u in
                metrosEntre(u.coordenada, s.coordenada) < 40
                    && (HorarioOSM.normalizar(u.nombre) == HorarioOSM.normalizar(s.nombre) || s.nombre == cosa.nombre || u.nombre == cosa.nombre)
            }
            if !repetido { unicos.append(s) }
        }
        sitios = Array(unicos.prefix(15))
        if sitios.isEmpty {
            aviso = (aviso.map { $0 + " " } ?? "") + "No he encontrado \(cosa == .bano ? "baños públicos" : cosa.nombre.lowercased() + "s") cerca."
        }
    }

    // MARK: Apple Maps

    private func apple(_ c: CLLocationCoordinate2D, categorias: [MKPointOfInterestCategory], radio: Double) async -> [SitioNecesario] {
        let peticion = MKLocalPointsOfInterestRequest(center: c, radius: radio)
        peticion.pointOfInterestFilter = MKPointOfInterestFilter(including: categorias)
        guard let items = try? await MKLocalSearch(request: peticion).start().mapItems else { return [] }
        return items.compactMap { sitio(de: $0, desde: c) }
    }

    private func porTexto(_ c: CLLocationCoordinate2D, consultas: [String], radio: Double) async -> [SitioNecesario] {
        var resultado: [SitioNecesario] = []
        for consulta in consultas {
            let peticion = MKLocalSearch.Request()
            peticion.naturalLanguageQuery = consulta
            peticion.region = MKCoordinateRegion(center: c, latitudinalMeters: radio * 2, longitudinalMeters: radio * 2)
            peticion.resultTypes = .pointOfInterest
            guard let items = try? await MKLocalSearch(request: peticion).start().mapItems else { continue }
            for item in items {
                guard let s = sitio(de: item, desde: c), s.metros <= radio * 1.5 else { continue }
                if !resultado.contains(where: { $0.id == s.id }) { resultado.append(s) }
            }
        }
        return resultado
    }

    private func sitio(de item: MKMapItem, desde c: CLLocationCoordinate2D) -> SitioNecesario? {
        guard let nombre = item.name?.recortado, !nombre.isEmpty else { return nil }
        let p = item.placemark.coordinate
        var s = SitioNecesario(
            id: "mk-\(nombre)-\(String(format: "%.5f,%.5f", p.latitude, p.longitude))",
            nombre: nombre,
            latitud: p.latitude,
            longitud: p.longitude
        )
        s.metros = metrosEntre(c, p)
        s.direccion = LectorEnlaces.direccionCorta(item)
        s.telefono = item.phoneNumber ?? ""
        return s
    }

    // MARK: Baños públicos (OpenStreetMap)

    private func banosPublicos(_ c: CLLocationCoordinate2D) async -> [SitioNecesario] {
        let consulta = String(format: "[out:json][timeout:15];nwr(around:900,%.6f,%.6f)[\"amenity\"=\"toilets\"];out center tags 30;", c.latitude, c.longitude)
        var comps = URLComponents(string: "https://overpass-api.de/api/interpreter")
        comps?.queryItems = [URLQueryItem(name: "data", value: consulta)]
        guard let url = comps?.url else { return [] }
        var peticion = URLRequest(url: url)
        peticion.timeoutInterval = 20
        peticion.setValue("NuestrasEscapadas/1.0 (app privada para iOS)", forHTTPHeaderField: "User-Agent")
        guard let respuesta = try? await URLSession.shared.data(for: peticion),
              let json = (try? JSONSerialization.jsonObject(with: respuesta.0)) as? [String: Any],
              let elementos = json["elements"] as? [[String: Any]] else { return [] }
        var lista: [SitioNecesario] = []
        for el in elementos {
            let tags = (el["tags"] as? [String: Any]) ?? [:]
            let acceso = (tags["access"] as? String) ?? ""
            if acceso == "private" || acceso == "no" { continue }
            var lat = el["lat"] as? Double
            var lon = el["lon"] as? Double
            if lat == nil, let centro = el["center"] as? [String: Any] {
                lat = centro["lat"] as? Double
                lon = centro["lon"] as? Double
            }
            guard let la = lat, let lo = lon else { continue }
            var detalles: [String] = []
            switch (tags["fee"] as? String) ?? "" {
            case "no": detalles.append("gratis")
            case "yes": detalles.append("de pago")
            default: break
            }
            if acceso == "customers" { detalles.append("solo clientes") }
            if (tags["wheelchair"] as? String) == "yes" { detalles.append("♿️") }
            var s = SitioNecesario(
                id: "osm-\((el["id"] as? Int) ?? 0)",
                nombre: (tags["name"] as? String) ?? "Baño público",
                latitud: la,
                longitud: lo
            )
            s.metros = metrosEntre(c, s.coordenada)
            s.detalle = detalles.joined(separator: " · ")
            lista.append(s)
        }
        return lista
    }
}

// ============================================================================
// BOTONES EN EL PLAN DE HOY
// ============================================================================

struct SeccionBotonNecesito: View {
    @Binding var hoja: HojaDetalle?

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("Necesito…")
                    .font(.subheadline.bold())
                HStack(spacing: 8) {
                    ForEach(CosaNecesaria.allCases) { cosa in
                        Button {
                            hoja = .necesito(cosa.rawValue)
                        } label: {
                            VStack(spacing: 2) {
                                Text(cosa.emoji)
                                    .font(.title3)
                                Text(cosa.corto)
                                    .font(.caption2)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(Color(uiColor: .tertiarySystemFill))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }
}

// ============================================================================
// VENTANA
// ============================================================================

struct NecesitoView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var buscador = BuscadorNecesario()

    let escapada: Escapada
    @State private var cosa: CosaNecesaria

    init(escapada: Escapada, inicial: CosaNecesaria) {
        self.escapada = escapada
        _cosa = State(initialValue: inicial)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("¿Qué necesitáis?", selection: $cosa) {
                        ForEach(CosaNecesaria.allCases) { c in
                            Text(c.emoji).tag(c)
                        }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(textoAyuda)
                }

                if let aviso = buscador.aviso {
                    Section {
                        Text(aviso)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                Section {
                    if buscador.buscando {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Buscando cerca…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(buscador.sitios) { s in
                        fila(s)
                    }
                } header: {
                    Text("\(cosa.emoji) \(cosa.nombre) · lo más cerca")
                }
            }
            .navigationTitle("Necesito…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await buscador.buscar(cosa, escapada: escapada) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(buscador.buscando)
                    .accessibilityLabel("Buscar otra vez")
                }
            }
            .task(id: cosa) {
                await buscador.buscar(cosa, escapada: escapada)
            }
        }
    }

    private var textoAyuda: String {
        switch cosa {
        case .bano: return "Baños públicos de OpenStreetMap y Apple Maps. Si no hay ninguno cerca, un café, un museo o un centro comercial suelen ser lo más rápido."
        case .farmacia: return "Las farmacias de guardia no salen aquí: si es de noche, mirad el cartel de la farmacia más cercana."
        case .cajero: return "Mejor los de bancos: los cajeros sueltos de la calle suelen cobrar más comisión. Si os ofrecen cobraros en euros, decid que no (pagad en la moneda local)."
        case .supermercado: return "Supermercados y tiendas de alimentación cerca."
        case .consigna: return "Para dejar las maletas entre el check-out y el vuelo o el tren. Algunas solo se reservan por internet."
        }
    }

    private func fila(_ s: SitioNecesario) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(s.nombre)
                .font(.subheadline.weight(.semibold))
            Text(s.detalle.isEmpty ? s.textoDistancia : "\(s.textoDistancia) · \(s.detalle)")
                .font(.caption)
                .foregroundStyle(.secondary)
            if !s.direccion.isEmpty {
                Text(s.direccion)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            HStack(spacing: 8) {
                BotonComoLlegar(lugar: LugarMapa(nombre: s.nombre, latitud: s.latitud, longitud: s.longitud), titulo: "Ir")
                if let tel = urlTelefono(s.telefono) {
                    BotonEnlace(titulo: "Llamar", url: tel, icono: "phone.fill")
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func urlTelefono(_ numero: String) -> URL? {
        let limpio = numero.filter { $0.isNumber || $0 == "+" }
        guard limpio.count >= 6 else { return nil }
        return URL(string: "tel:\(limpio)")
    }
}
