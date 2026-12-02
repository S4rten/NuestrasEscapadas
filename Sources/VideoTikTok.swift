import SwiftUI
import MapKit
import CoreLocation

// ============================================================================
// LO QUE LA APP «VE» DE UN VÍDEO DE TIKTOK (sin descargar el vídeo)
// La página pública de cada vídeo trae, además de la descripción:
//  · La etiqueta de ubicación que pone el creador: a veces el local exacto con
//    su dirección y otras solo la zona o la ciudad (que sirve para buscar cerca).
//  · El texto que sale escrito en pantalla (si se puso con las herramientas de TikTok).
//  · La transcripción automática de lo que se dice (los subtítulos de TikTok).
// Con todo eso se sacan pistas ("📍Grama Lounge", "Calle de la Cruz, 19",
// "Visitamos Xatruch"…), se buscan en el mapa y cada sitio sale con el porqué
// ("Etiqueta de TikTok · Sale escrito en el vídeo · Lo dicen en el vídeo").
// TikTok no lo ofrece de forma oficial: se lee la página como haría el
// navegador. Si un día cambia, la app sigue con lo de antes (la descripción).
// ============================================================================

// MARK: - Lo que trae la página del vídeo

struct EtiquetaTikTok {
    let nombre: String
    let direccion: String
    let ciudad: String

    /// Solo dice la ciudad o la región ("Madrid" · "Madrid, Spain"), no un sitio concreto.
    var esCiudad: Bool {
        let n = HorarioOSM.normalizar(nombre)
        guard !n.isEmpty else { return true }
        if n == HorarioOSM.normalizar(ciudad) { return true }
        let dir = HorarioOSM.normalizar(direccion)
        return !direccion.contains(where: { $0.isNumber }) && (dir.isEmpty || dir.contains(n))
    }

    /// La dirección lleva número de portal ("…, 1, …") y no solo el código postal: es un local concreto.
    var tieneNumero: Bool {
        HorarioOSM.normalizar(direccion).split(separator: " ").contains { parte in
            parte.count <= 4 && parte.first?.isNumber == true
        }
    }
}

struct DatosVideoTikTok {
    var descripcion = ""
    var portada: URL? = nil
    var etiqueta: EtiquetaTikTok? = nil
    var textosEnPantalla: [String] = []     // cada rótulo tal cual (puede tener varias líneas)
    var transcripcion = ""                   // lo que se dice (subtítulos automáticos de TikTok)
}

enum LectorTikTok {
    private static let navegador = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    /// Lee la página del vídeo. nil si TikTok no la da (vídeo privado o borrado, página distinta…).
    static func leer(_ url: URL) async -> DatosVideoTikTok? {
        var peticion = URLRequest(url: url)
        peticion.timeoutInterval = 12
        peticion.setValue(navegador, forHTTPHeaderField: "User-Agent")
        guard let resultado = try? await URLSession.shared.data(for: peticion),
              let html = String(data: resultado.0, encoding: .utf8),
              let item = datosDelVideo(html) else { return nil }

        var datos = DatosVideoTikTok()
        datos.descripcion = ((item["desc"] as? String) ?? "").recortado
        // Publicaciones de fotos: el título va aparte.
        if let fotos = item["imagePost"] as? [String: Any],
           let titulo = (fotos["title"] as? String)?.recortado, !titulo.isEmpty, !datos.descripcion.contains(titulo) {
            datos.descripcion = datos.descripcion.isEmpty ? titulo : titulo + "\n" + datos.descripcion
        }

        // Etiqueta de ubicación ("poi").
        if let poi = item["poi"] as? [String: Any],
           let nombre = (poi["name"] as? String)?.recortado, !nombre.isEmpty {
            datos.etiqueta = EtiquetaTikTok(
                nombre: nombre,
                direccion: ((poi["address"] as? String) ?? "").recortado,
                ciudad: ((poi["city"] as? String) ?? "").recortado
            )
        }

        // Texto puesto en pantalla con las herramientas de TikTok.
        for pegatina in (item["stickersOnItem"] as? [[String: Any]]) ?? [] {
            for texto in (pegatina["stickerText"] as? [String]) ?? [] {
                let limpio = texto.recortado
                if !limpio.isEmpty && !datos.textosEnPantalla.contains(limpio) {
                    datos.textosEnPantalla.append(limpio)
                }
            }
        }

        if let video = item["video"] as? [String: Any] {
            for clave in ["cover", "originCover", "dynamicCover"] where datos.portada == nil {
                if let texto = video[clave] as? String, !texto.isEmpty, let u = URL(string: texto) {
                    datos.portada = u
                }
            }
            if let subtitulos = video["subtitleInfos"] as? [[String: Any]], !subtitulos.isEmpty {
                datos.transcripcion = await transcripcion(subtitulos)
            }
        }
        return datos
    }

    /// Los datos del vídeo que van dentro de la página (en un bloque JSON).
    private static func datosDelVideo(_ html: String) -> [String: Any]? {
        guard let marca = html.range(of: "id=\"__UNIVERSAL_DATA_FOR_REHYDRATION__\""),
              let abre = html.range(of: ">", range: marca.upperBound..<html.endIndex),
              let cierra = html.range(of: "</script>", range: abre.upperBound..<html.endIndex) else { return nil }
        let json = String(html[abre.upperBound..<cierra.lowerBound])
        guard let datos = json.data(using: .utf8),
              let raiz = (try? JSONSerialization.jsonObject(with: datos)) as? [String: Any],
              let ambito = raiz["__DEFAULT_SCOPE__"] as? [String: Any] else { return nil }
        // La página para móvil y la de ordenador lo guardan con nombres distintos.
        for clave in ["webapp.reflow.video.detail", "webapp.video-detail"] {
            if let detalle = ambito[clave] as? [String: Any],
               let info = detalle["itemInfo"] as? [String: Any],
               let item = info["itemStruct"] as? [String: Any] {
                return item
            }
        }
        return nil
    }

    /// Lo que se dice en el vídeo: primero los subtítulos reconocidos de la voz (ASR),
    /// y solo si no hay, los traducidos (MT).
    private static func transcripcion(_ subtitulos: [[String: Any]]) async -> String {
        let ordenados = subtitulos.sorted { a, b in
            let pa = (a["Source"] as? String) == "ASR" ? 0 : 1
            let pb = (b["Source"] as? String) == "ASR" ? 0 : 1
            return pa < pb
        }
        for s in ordenados.prefix(2) {
            guard let direccion = s["Url"] as? String, let url = URL(string: direccion) else { continue }
            var peticion = URLRequest(url: url)
            peticion.timeoutInterval = 10
            guard let resultado = try? await URLSession.shared.data(for: peticion),
                  let vtt = String(data: resultado.0, encoding: .utf8) else { continue }
            let texto = textoDeSubtitulos(vtt)
            if !texto.isEmpty { return texto }
        }
        return ""
    }

    /// El texto de unos subtítulos WebVTT, sin horas ni números de línea.
    static func textoDeSubtitulos(_ vtt: String) -> String {
        var lineas: [String] = []
        for bruta in vtt.components(separatedBy: .newlines) {
            let l = bruta.recortado
            if l.isEmpty || l == "WEBVTT" || l.contains("-->") || l.allSatisfy({ $0.isNumber }) { continue }
            if l.hasPrefix("NOTE") || l.hasPrefix("STYLE") || l.hasPrefix("Kind:") || l.hasPrefix("Language:") { continue }
            lineas.append(l)
        }
        return String(lineas.joined(separator: " ").prefix(4000))
    }
}

// MARK: - Pistas

/// De dónde sale cada pista y cuánto se fía la app de ella.
enum TipoPista: Int {
    case pantallaMarcada        // "📍Grama Lounge" escrito en el vídeo
    case descripcionMarcada     // "📍 C. de Serrano, 93" en la descripción
    case pantalla               // "Visitamos Xatruch" o una dirección escrita en el vídeo
    case descripcion            // "…en un local llamado Vira Vira Gyros…"
    case pantallaDebil          // una línea corta con mayúsculas en pantalla
    case descripcionDebil       // nombres propios sueltos de la descripción
    case dicho                  // de la transcripción (puede tener errores)

    var puntos: Int {
        switch self {
        case .pantallaMarcada: return 90
        case .descripcionMarcada: return 80
        case .pantalla: return 70
        case .descripcion: return 65
        case .pantallaDebil: return 45
        case .descripcionDebil: return 40
        case .dicho: return 30
        }
    }

    var motivo: String {
        switch self {
        case .pantallaMarcada, .pantalla, .pantallaDebil: return "🔤 Sale escrito en el vídeo"
        case .descripcionMarcada, .descripcion, .descripcionDebil: return "📝 En la descripción"
        case .dicho: return "🗣️ Lo dicen en el vídeo"
        }
    }
}

struct PistaSitio {
    let texto: String
    let tipo: TipoPista
    let esDireccion: Bool
}

/// Un sitio del mapa que puede ser el del vídeo, con el porqué.
struct SitioDelVideo {
    var lugar: LugarElegido
    var motivos: [String]
    var puntos: Int
}

enum DetectiveVideo {
    static let motivoEtiqueta = "📍 Etiqueta de ubicación de TikTok"
    static let motivoZona = "📍 En la zona de la etiqueta de TikTok"

    /// Todas las pistas del vídeo, de la más segura a la menos.
    static func pistas(_ v: DatosVideoTikTok, textoPegado: String, nombresDelTexto: [String], escapada: Escapada) -> [PistaSitio] {
        var lista: [PistaSitio] = []
        // Ni la ciudad ni el país del viaje son el nombre de un sitio.
        var excluidos: Set<String> = [HorarioOSM.normalizar(escapada.destino), HorarioOSM.normalizar(escapada.titulo)]
        if !escapada.paisCodigo.isEmpty { excluidos.insert(HorarioOSM.normalizar(Paises.nombre(escapada.paisCodigo))) }
        if let e = v.etiqueta {
            excluidos.insert(HorarioOSM.normalizar(e.ciudad))
            if e.esCiudad { excluidos.insert(HorarioOSM.normalizar(e.nombre)) }
        }
        excluidos.remove("")

        let ciudadesDelViaje = excluidos
        func anadir(_ bruto: String, _ tipo: TipoPista) {
            let t = LectorEnlaces.quitarEmojis(bruto)
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            guard t.count >= 3, t.count <= 80 else { return }
            let n = HorarioOSM.normalizar(t)
            guard n.count >= 3, !excluidos.contains(n), !vacias.contains(n) else { return }
            let palabrasPista = n.split(separator: " ").map(String.init)
            // "Un restaurante marroquí…": no es un nombre.
            if let primera = palabrasPista.first, ["un", "una", "unos", "unas"].contains(primera) { return }
            let esDireccion = pareceDireccion(t)
            // Las pistas flojas con la ciudad dentro ("MALASAÑA MADRID") suelen ser la zona, no el sitio.
            if tipo.puntos < 50 && !esDireccion && palabrasPista.contains(where: { ciudadesDelViaje.contains($0) }) { return }
            if let i = lista.firstIndex(where: { p in
                let m = HorarioOSM.normalizar(p.texto)
                // La misma dirección escrita más larga o más corta también cuenta como repetida.
                return m == n || (esDireccion && p.esDireccion && (m.contains(n) || n.contains(m)))
            }) {
                // Ya estaba: se queda la versión más segura.
                if tipo.puntos > lista[i].tipo.puntos {
                    lista[i] = PistaSitio(texto: lista[i].texto, tipo: tipo, esDireccion: lista[i].esDireccion)
                }
                return
            }
            lista.append(PistaSitio(texto: t, tipo: tipo, esDireccion: esDireccion))
        }

        /// Lo que va tras un 📍: a veces "Nombre, dirección" todo junto.
        func anadirMarcado(_ s: String, _ tipo: TipoPista) {
            if let coma = s.firstIndex(of: ",") {
                let antes = String(s[..<coma]).recortado
                let despues = String(s[s.index(after: coma)...]).recortado
                if !tieneCalle(antes) && pareceDireccion(despues) {
                    anadir(antes, tipo)
                    anadir(despues, tipo)
                    return
                }
            }
            anadir(s, tipo)
        }

        // 1) Lo escrito en pantalla.
        for rotulo in v.textosEnPantalla {
            let seguido = rotulo.replacingOccurrences(of: "\n", with: " ")
            let marcados = trasMarcas(rotulo)
            for s in marcados { anadirMarcado(s, .pantallaMarcada) }
            for d in direcciones(en: seguido) {
                anadir(d.direccion, .pantalla)
                if let nombre = d.nombre { anadir(nombre, .pantalla) }
            }
            for n in nombresTrasClave(seguido, claves: clavesEscritas, soloMayusculas: true) { anadir(n, .pantalla) }
            for n in nombresTrasClave(seguido, claves: clavesFlojas, soloMayusculas: true) { anadir(n, .pantallaDebil) }
            if marcados.isEmpty {
                for linea in rotulo.components(separatedBy: .newlines) where esLineaNombre(linea) {
                    anadir(linea, .pantallaDebil)
                }
            }
        }

        // 2) La descripción (y lo que acompañaba al enlace al pegarlo).
        let descripcion = [textoPegado, v.descripcion].filter { !$0.recortado.isEmpty }.joined(separator: "\n")
        for s in trasMarcas(descripcion) { anadirMarcado(s, .descripcionMarcada) }
        for d in direcciones(en: descripcion) {
            anadir(d.direccion, .descripcion)
            if let nombre = d.nombre { anadir(nombre, .descripcion) }
        }
        for n in nombresTrasClave(descripcion, claves: clavesEscritas, soloMayusculas: true) { anadir(n, .descripcion) }
        for n in nombresTrasClave(descripcion, claves: clavesFlojas, soloMayusculas: true) { anadir(n, .descripcionDebil) }
        for n in mayusculas(en: descripcion).prefix(3) { anadir(n, .descripcionDebil) }
        for n in nombresDelTexto.prefix(4) { anadir(n, .descripcionDebil) }

        // 3) Lo que se dice (la transcripción tiene errores: es lo menos seguro).
        for n in nombresTrasClave(v.transcripcion, claves: clavesDichas, soloMayusculas: false).prefix(2) {
            anadir(n, .dicho)
        }
        return lista.sorted { $0.tipo.puntos > $1.tipo.puntos }
    }

    // MARK: Buscar en el mapa

    /// Busca las pistas en el mapa y ordena los sitios por lo seguros que son.
    static func buscar(_ v: DatosVideoTikTok, pistas: [PistaSitio], escapada: Escapada) async -> [SitioDelVideo] {
        var encontrados: [SitioDelVideo] = []
        func anadir(_ nuevo: SitioDelVideo) {
            if let i = encontrados.firstIndex(where: { mismoSitio($0.lugar, nuevo.lugar) }) {
                var nuevos = 0
                for m in nuevo.motivos where !encontrados[i].motivos.contains(m) {
                    encontrados[i].motivos.append(m)
                    nuevos += 1
                }
                encontrados[i].puntos = max(encontrados[i].puntos, nuevo.puntos) + (nuevos > 0 ? 15 : 0)
            } else {
                encontrados.append(nuevo)
            }
        }

        // Dónde buscar: en la zona de la etiqueta de TikTok (si la hay) o en el destino del viaje.
        let destino: CLLocationCoordinate2D? = {
            guard let lat = escapada.latitud, let lon = escapada.longitud else { return nil }
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }()
        var zona: CLLocationCoordinate2D? = nil
        if let e = v.etiqueta {
            let texto = e.direccion.isEmpty ? [e.nombre, e.ciudad].filter { !$0.isEmpty }.joined(separator: ", ") : e.direccion
            zona = await geocodificar(texto, cerca: destino)
        }
        let etiquetaConcreta = v.etiqueta.map { !$0.esCiudad } ?? false
        let centro = zona ?? destino
        let radio: Double = (zona != nil && etiquetaConcreta) ? 4_000 : 30_000

        // 1) La etiqueta, si es un local concreto (no una calle, un barrio o una parada de metro).
        if let e = v.etiqueta, etiquetaConcreta, let c = centro {
            if let item = await buscarNegocios(e.nombre, cerca: c, radio: 1_500, escapada: escapada).first {
                anadir(SitioDelVideo(lugar: lugar(item), motivos: [motivoEtiqueta], puntos: 100))
            } else if e.tieneNumero, let z = zona {
                anadir(SitioDelVideo(
                    lugar: LugarElegido(nombre: e.nombre, direccion: e.direccion, latitud: z.latitude, longitud: z.longitude),
                    motivos: [motivoEtiqueta],
                    puntos: 85
                ))
            }
        }

        // 2) Las pistas, de la más segura a la menos.
        let nombresPistas = pistas.filter { !$0.esDireccion }.map { $0.texto } + (v.etiqueta.map { [$0.nombre] } ?? [])
        let ciudadEtiqueta = v.etiqueta?.ciudad ?? ""
        let ciudad = ciudadEtiqueta.isEmpty ? escapada.destino : ciudadEtiqueta
        var busquedas = 0
        for p in pistas {
            if busquedas >= 8 { break }
            // Con algo ya muy seguro, no hace falta seguir con las pistas flojas.
            if p.tipo.puntos < 50 && encontrados.contains(where: { $0.puntos >= 85 }) { break }
            busquedas += 1
            if p.esDireccion {
                let yaLlevaCiudad = ciudad.isEmpty || HorarioOSM.normalizar(p.texto).contains(HorarioOSM.normalizar(ciudad))
                let texto = yaLlevaCiudad ? p.texto : "\(p.texto), \(ciudad)"
                guard let c = await geocodificar(texto, cerca: centro) else { continue }
                // Qué locales hay justo en esa dirección.
                let negocios = await negociosEn(c, radio: 60)
                if let item = negocios.first(where: { n in nombresPistas.contains { nombresParecidos($0, n.name ?? "") } }) {
                    anadir(SitioDelVideo(lugar: lugar(item), motivos: [p.tipo.motivo], puntos: p.tipo.puntos + 10))
                } else if negocios.count == 1, let item = negocios.first {
                    anadir(SitioDelVideo(lugar: lugar(item), motivos: ["📮 El único local en la dirección del vídeo"], puntos: p.tipo.puntos - 15))
                } else {
                    let nombre = nombresPistas.first ?? p.texto
                    anadir(SitioDelVideo(
                        lugar: LugarElegido(nombre: nombre, direccion: p.texto, latitud: c.latitude, longitud: c.longitude),
                        motivos: ["📮 La dirección del vídeo"],
                        puntos: p.tipo.puntos - 20
                    ))
                }
            } else {
                for item in await buscarNegocios(p.texto, cerca: centro, radio: radio, escapada: escapada).prefix(2) {
                    anadir(SitioDelVideo(lugar: lugar(item), motivos: [p.tipo.motivo], puntos: p.tipo.puntos))
                }
            }
        }

        // 3) Lo que más cuenta: que varias cosas del vídeo digan lo mismo.
        let pantalla = v.textosEnPantalla.joined(separator: " ")
        for i in encontrados.indices {
            let nombre = encontrados[i].lugar.nombre
            var motivos = encontrados[i].motivos
            var puntos = encontrados[i].puntos
            if !motivos.contains(TipoPista.pantalla.motivo) && menciona(nombre, en: pantalla) {
                motivos.append(TipoPista.pantalla.motivo)
                puntos += 15
            }
            if !motivos.contains(TipoPista.descripcion.motivo) && menciona(nombre, en: v.descripcion) {
                motivos.append(TipoPista.descripcion.motivo)
                puntos += 10
            }
            if !motivos.contains(TipoPista.dicho.motivo) && menciona(nombre, en: v.transcripcion) {
                motivos.append(TipoPista.dicho.motivo)
                puntos += 15
            }
            if let e = v.etiqueta, etiquetaConcreta, !motivos.contains(motivoEtiqueta), nombresParecidos(e.nombre, nombre) {
                motivos.append(motivoEtiqueta)
                puntos += 20
            }
            if let z = zona, etiquetaConcreta, !motivos.contains(motivoEtiqueta), !motivos.contains(motivoZona),
               metrosEntre(z, encontrados[i].lugar.coordenada) < 1_500 {
                motivos.append(motivoZona)
                puntos += 10
            }
            if let d = destino {
                let km = Int(metrosEntre(d, encontrados[i].lugar.coordenada) / 1000)
                if km > 80 {
                    motivos.append("⚠️ A \(km) km del destino del viaje")
                    puntos -= 20
                }
            }
            encontrados[i].motivos = motivos
            encontrados[i].puntos = puntos
        }
        return Array(encontrados.sorted { $0.puntos > $1.puntos }.prefix(5))
    }

    // MARK: Apple Maps

    /// Categorías que nunca son "el sitio del vídeo" (paradas, bancos, aparcamientos…).
    private static let noNegocios: [MKPointOfInterestCategory] = [
        .publicTransport, .parking, .atm, .bank, .evCharger, .gasStation, .police, .postOffice,
        .school, .university, .hospital, .pharmacy, .fireStation, .restroom, .laundry, .carRental
    ]

    /// Locales con un nombre parecido cerca de un punto.
    private static func buscarNegocios(_ texto: String, cerca c: CLLocationCoordinate2D?, radio: Double, escapada: Escapada) async -> [MKMapItem] {
        let peticion = MKLocalSearch.Request()
        peticion.resultTypes = .pointOfInterest
        peticion.pointOfInterestFilter = MKPointOfInterestFilter(excluding: noNegocios)
        if let c = c {
            peticion.naturalLanguageQuery = texto
            peticion.region = MKCoordinateRegion(center: c, latitudinalMeters: radio * 2, longitudinalMeters: radio * 2)
        } else {
            peticion.naturalLanguageQuery = escapada.destino.isEmpty ? texto : "\(texto), \(escapada.destino)"
        }
        guard let items = try? await MKLocalSearch(request: peticion).start().mapItems else { return [] }
        return items.filter { item in
            guard let nombre = item.name, nombresParecidos(texto, nombre) else { return false }
            if let c = c { return metrosEntre(c, item.placemark.coordinate) <= radio * 2.5 }
            return true
        }
    }

    /// Locales que hay justo en un punto (por ejemplo, en la dirección del vídeo).
    private static func negociosEn(_ c: CLLocationCoordinate2D, radio: Double) async -> [MKMapItem] {
        let peticion = MKLocalPointsOfInterestRequest(center: c, radius: radio)
        peticion.pointOfInterestFilter = MKPointOfInterestFilter(excluding: noNegocios)
        guard let items = try? await MKLocalSearch(request: peticion).start().mapItems else { return [] }
        return items.sorted { metrosEntre(c, $0.placemark.coordinate) < metrosEntre(c, $1.placemark.coordinate) }
    }

    private static func geocodificar(_ texto: String, cerca c: CLLocationCoordinate2D?) async -> CLLocationCoordinate2D? {
        guard !texto.recortado.isEmpty else { return nil }
        let region: CLRegion? = c.map { CLCircularRegion(center: $0, radius: 50_000, identifier: "destino") }
        let marcas = try? await CLGeocoder().geocodeAddressString(texto, in: region, preferredLocale: nil)
        return marcas?.first?.location?.coordinate
    }

    private static func lugar(_ item: MKMapItem) -> LugarElegido {
        let c = item.placemark.coordinate
        return LugarElegido(nombre: item.name ?? "Sitio del vídeo", direccion: LectorEnlaces.direccionCorta(item),
                            latitud: c.latitude, longitud: c.longitude)
    }

    private static func mismoSitio(_ a: LugarElegido, _ b: LugarElegido) -> Bool {
        let metros = metrosEntre(a.coordenada, b.coordenada)
        return metros < 25 || (metros < 200 && nombresParecidos(a.nombre, b.nombre))
    }

    // MARK: Comparar nombres

    /// Palabras que no distinguen un sitio de otro.
    private static let genericas: Set<String> = [
        "restaurante", "restaurant", "ristorante", "bar", "cafe", "coffee", "cafeteria", "taberna", "tasca",
        "pizzeria", "trattoria", "bistro", "street", "food", "the", "los", "las", "del", "con", "and", "por",
        "una", "uno", "para", "club", "house", "casa", "grill", "kitchen", "cocina", "comida", "lounge", "shop"
    ]

    /// Textos que no son el nombre de ningún sitio.
    private static let vacias: Set<String> = [
        "restaurante", "restaurant", "bar", "cafe", "comida", "probamos", "probando", "visitamos", "visitando",
        "hoy", "parte", "part", "menu", "precio", "precios", "brutal", "terraza", "nuevo", "nueva", "aqui"
    ]

    private static func palabras(_ t: String) -> [String] {
        HorarioOSM.normalizar(t).split(separator: " ").map(String.init).filter { $0.count >= 3 && !genericas.contains($0) }
    }

    /// ¿Es el mismo nombre? ("Grama Lounge" ≈ "GRAMA Bar", "Xatruch" ≈ "Xatruch HN").
    static func nombresParecidos(_ a: String, _ b: String) -> Bool {
        let x = HorarioOSM.normalizar(a)
        let y = HorarioOSM.normalizar(b)
        guard x.count >= 3, y.count >= 3 else { return false }
        if " \(x) ".contains(" \(y) ") || " \(y) ".contains(" \(x) ") { return true }
        let px = palabras(a)
        let py = palabras(b)
        guard !px.isEmpty, !py.isEmpty else { return false }
        let comunes = px.filter { p in py.contains { q in parecidas(p, q) } }.count
        return comunes >= max(1, (min(px.count, py.count) + 1) / 2)
    }

    /// ¿Sale ese nombre en el texto? Admite una letra cambiada en las palabras largas,
    /// porque la transcripción a veces se equivoca ("yatruch" por "Xatruch").
    static func menciona(_ nombre: String, en texto: String) -> Bool {
        guard !texto.isEmpty else { return false }
        let n = HorarioOSM.normalizar(nombre)
        let t = HorarioOSM.normalizar(texto)
        guard n.count >= 3 else { return false }
        if " \(t) ".contains(" \(n) ") { return true }
        let claves = palabras(nombre).filter { $0.count >= 4 }
        guard !claves.isEmpty else { return false }
        let palabrasTexto = Set(t.split(separator: " ").map(String.init))
        let encontradas = claves.filter { c in
            palabrasTexto.contains(c) || palabrasTexto.contains { parecidas(c, $0) }
        }.count
        return encontradas >= max(1, (claves.count + 1) / 2)
    }

    /// Palabras casi iguales (una letra de diferencia en las largas).
    private static func parecidas(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        guard min(a.count, b.count) >= 5, abs(a.count - b.count) <= 1 else { return false }
        return distanciaEdicion(a, b) <= (min(a.count, b.count) >= 8 ? 2 : 1)
    }

    private static func distanciaEdicion(_ a: String, _ b: String) -> Int {
        let x = Array(a)
        let y = Array(b)
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var anterior = Array(0...y.count)
        var actual = Array(repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            actual[0] = i
            for j in 1...y.count {
                let coste = x[i - 1] == y[j - 1] ? 0 : 1
                actual[j] = min(anterior[j] + 1, actual[j - 1] + 1, anterior[j - 1] + coste)
            }
            swap(&anterior, &actual)
        }
        return anterior[y.count]
    }

    // MARK: Leer pistas en un texto

    private static let marcas = ["📍", "📌", "ubicación:", "ubicacion:", "dirección:", "direccion:", "location:", "address:", "dónde:", "donde:"]

    /// Lo que va detrás de cada 📍 (hasta el siguiente emoji, hashtag, mención o salto de línea).
    static func trasMarcas(_ texto: String) -> [String] {
        var resultado: [String] = []
        for marca in marcas {
            var desde = texto.startIndex
            while desde < texto.endIndex,
                  let r = texto.range(of: marca, options: [.caseInsensitive], range: desde..<texto.endIndex) {
                var trozo = ""
                for ch in texto[r.upperBound...] {
                    if ch == "\n" || ch == "#" || ch == "@" || ch == "|" || ch == "•" { break }
                    if esEmoji(ch) && !trozo.recortado.isEmpty { break }
                    trozo.append(ch)
                    if trozo.count > 120 { break }
                }
                let limpio = LectorEnlaces.quitarEmojis(trozo)
                    .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
                if !limpio.isEmpty { resultado.append(limpio) }
                desde = r.upperBound
            }
        }
        return resultado
    }

    private static func esEmoji(_ ch: Character) -> Bool {
        guard let s = ch.unicodeScalars.first else { return false }
        return s.properties.isEmojiPresentation || (s.properties.isEmoji && s.value >= 0x2100)
    }

    /// Palabras que indican una calle (para reconocer direcciones).
    private static let palabrasCalle: Set<String> = [
        "calle", "c", "cl", "avenida", "avda", "av", "plaza", "pza", "placa", "paseo", "travesia", "ronda",
        "glorieta", "cuesta", "carrer", "rua", "via", "viale", "piazza", "corso", "rue", "boulevard", "street",
        "st", "road", "avenue", "ave", "platz", "strasse", "praca", "largo", "calcada", "travessa"
    ]

    private static func tieneCalle(_ t: String) -> Bool {
        HorarioOSM.normalizar(t).split(separator: " ").contains { palabrasCalle.contains(String($0)) }
    }

    /// "Calle de la Cruz, 19" · "C. de Serrano, 93" · "Travesía Villaescusa 6"
    static func pareceDireccion(_ t: String) -> Bool {
        let partes = HorarioOSM.normalizar(t).split(separator: " ").map(String.init)
        guard partes.count >= 2, partes.count <= 14 else { return false }
        let conNumero = partes.contains { p in p.count <= 5 && p.allSatisfy { $0.isNumber } }
        return conNumero && partes.contains { palabrasCalle.contains($0) }
    }

    /// Una calle y su número. Las palabras que también se usan para otras cosas ("todo cuesta 9 €",
    /// "otra ronda", "un rato largo") solo cuentan con mayúscula: Cuesta, Ronda, Largo, Via.
    private static let patronDireccion: NSRegularExpression? = try? NSRegularExpression(
        pattern: "\\b((?i:calle|c/|c\\.|avenida|avda\\.?|av\\.|plaza|pza\\.?|paseo|travesía|travesia|glorieta|carrer|rua|rúa|viale|piazza|corso|rue|boulevard|street|avenue|platz|straße|strasse|praça|praca|calçada|travessa)|Ronda|Cuesta|Largo|Via)\\s+[^\\n#@|•;:]{2,45}?,?\\s+\\d{1,4}[a-zA-Z]?\\b"
    )

    /// Direcciones escritas en un texto y, si lo hay, el nombre que va justo delante
    /// ("Nuestra Afición al Paladar : Travesía Villaescusa 6").
    static func direcciones(en texto: String) -> [(direccion: String, nombre: String?)] {
        guard let patron = patronDireccion else { return [] }
        var resultado: [(direccion: String, nombre: String?)] = []
        let rango = NSRange(texto.startIndex..., in: texto)
        for m in patron.matches(in: texto, range: rango) {
            guard let r = Range(m.range, in: texto) else { continue }
            let direccion = String(texto[r]).recortado
            resultado.append((direccion, nombreAntes(texto, r.lowerBound)))
        }
        return resultado
    }

    /// El nombre que va justo delante de una dirección, en la misma frase.
    private static func nombreAntes(_ texto: String, _ hasta: String.Index) -> String? {
        var trozo: [Character] = []
        var i = hasta
        while i > texto.startIndex {
            i = texto.index(before: i)
            let ch = texto[i]
            if ch == "\n" || ".!?•|()".contains(ch) || esEmoji(ch) { break }
            trozo.insert(ch, at: 0)
            if trozo.count > 80 { return nil }
        }
        let t = String(trozo).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":-–,·")))
        let cuantas = t.split(separator: " ").count
        guard (1...6).contains(cuantas), t.first?.isUppercase == true, !pareceDireccion(t) else { return nil }
        return t
    }

    /// Palabras que suelen ir justo antes del nombre del sitio.
    private static let clavesEscritas: [[String]] = [
        ["visitamos"], ["visitando"], ["visitado"], ["visito"], ["visite"], ["llamado"], ["llamada"], ["se", "llama"],
        ["local"], ["restaurante"], ["restaurant"], ["ristorante"], ["bar"], ["cafeteria"], ["taberna"], ["pizzeria"],
        ["trattoria"], ["bienvenidos", "a"], ["called"], ["visited"], ["welcome", "to"]
    ]

    /// Detrás de estas a veces va el sitio y a veces un plato ("Probando Gyros"): pistas flojas.
    private static let clavesFlojas: [[String]] = [
        ["probamos"], ["probando"], ["fuimos", "a"], ["vamos", "a"], ["estamos", "en"], ["os", "llevo", "a"], ["trying"]
    ]

    /// En lo que se dice, solo las más claras (la transcripción no pone mayúsculas a los nombres).
    private static let clavesDichas: [[String]] = [
        ["visitamos"], ["visitando"], ["llamado"], ["llamada"], ["se", "llama"]
    ]

    private static let conectores: Set<String> = [
        "de", "del", "la", "el", "los", "las", "y", "&", "di", "da", "do", "e", "the", "of", "and", "le", "les"
    ]

    /// "…hoy visitamos Xatruch HN un restaurante…" → "Xatruch HN".
    static func nombresTrasClave(_ texto: String, claves: [[String]], soloMayusculas: Bool) -> [String] {
        let fichas = texto.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).map(String.init)
        let normales = fichas.map { HorarioOSM.normalizar($0) }
        var resultado: [String] = []
        var i = 0
        while i < fichas.count {
            guard let clave = claves.first(where: { c in
                i + c.count <= normales.count && Array(normales[i..<(i + c.count)]) == c
            }) else {
                i += 1
                continue
            }
            var j = i + clave.count
            var nombre: [String] = []
            while j < fichas.count && nombre.count < 5 {
                let bruta = fichas[j]
                // Una mención justo detrás ("visito @caluana.madrid"): el nombre de la cuenta.
                if nombre.isEmpty && bruta.hasPrefix("@") {
                    let cuenta = bruta.dropFirst().split(whereSeparator: { $0 == "." || $0 == "_" }).map(String.init)
                    if let primera = cuenta.first, primera.count >= 3 { nombre.append(primera.capitalized) }
                    break
                }
                let limpia = LectorEnlaces.quitarEmojis(bruta).trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces))
                if limpia.isEmpty {
                    j += 1                          // un emoji suelto ("➡️")
                    continue
                }
                let finDeFrase = [",", ".", ":", "!", "?"].contains(where: { bruta.hasSuffix($0) })
                let mayuscula = limpia.first?.isUppercase == true
                let numero = limpia.first?.isNumber == true && !nombre.isEmpty
                if mayuscula || numero || (!soloMayusculas && nombre.count < 2) {
                    nombre.append(limpia)
                } else if conectores.contains(limpia.lowercased()), !nombre.isEmpty, j + 1 < fichas.count,
                          LectorEnlaces.quitarEmojis(fichas[j + 1]).first?.isUppercase == true {
                    nombre.append(limpia)
                } else {
                    break
                }
                j += 1
                if finDeFrase { break }
            }
            while let ultima = nombre.last, conectores.contains(ultima.lowercased()) {
                nombre.removeLast()
            }
            if !nombre.isEmpty { resultado.append(nombre.joined(separator: " ")) }
            i = max(j, i + 1)
        }
        return resultado
    }

    /// Palabras en MAYÚSCULAS que no suelen ser nombres de sitios.
    private static let mayusculasVacias: Set<String> = [
        "brutal", "top", "pov", "xxl", "omg", "wow", "fyp", "new", "enormes", "gratis", "super", "nuevo", "oferta",
        "tip", "tips", "parte", "part", "vlog", "food", "foodie", "recomendaciones", "nota", "importante", "ojo",
        "hoy", "playa", "menu", "precio", "precios", "comida", "restaurante"
    ]

    /// Si un grupo en MAYÚSCULAS lleva alguna de estas, es una frase y no un nombre
    /// ("VISITANDO UN RESTAURANTE MARROQUÍ").
    private static let noEnNombres: Set<String> = [
        "un", "una", "unos", "unas", "visitando", "visitamos", "probando", "probamos", "comiendo", "restaurante",
        "restaurantes", "mejor", "mejores", "barato", "baratos", "nuevo", "nueva", "aqui"
    ]

    /// Nombres escritos en MAYÚSCULAS en un texto ("CAMINO", "VIRA VIRA GYROS").
    static func mayusculas(en texto: String) -> [String] {
        var resultado: [String] = []
        var actual: [String] = []
        func cerrar() {
            if !actual.isEmpty && actual.count <= 4 && actual.contains(where: { $0.count >= 4 }) {
                let t = actual.joined(separator: " ")
                let n = HorarioOSM.normalizar(t)
                let esFrase = n.split(separator: " ").contains { noEnNombres.contains(String($0)) }
                if !mayusculasVacias.contains(n) && !esFrase { resultado.append(t) }
            }
            actual = []
        }
        for trozo in texto.split(whereSeparator: { $0 == " " || $0 == "\n" }) {
            let bruta = String(trozo)
            let limpia = LectorEnlaces.quitarEmojis(bruta).trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces))
            let letras = limpia.filter { $0.isLetter }
            if bruta.hasPrefix("#") || bruta.hasPrefix("@") || letras.count < 2
                || letras != letras.uppercased() || letras == letras.lowercased() {
                cerrar()
                continue
            }
            actual.append(limpia)
            if bruta.hasSuffix(",") || bruta.hasSuffix(".") { cerrar() }
        }
        cerrar()
        return resultado
    }

    /// Una línea corta de pantalla que parece un nombre ("Cachapas XXL" sí; "Cocktails y zumos naturales" no).
    private static func esLineaNombre(_ linea: String) -> Bool {
        let t = LectorEnlaces.quitarEmojis(linea).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        let partes = t.split(separator: " ")
        guard (1...4).contains(partes.count), t.count >= 3, t.count <= 40, !pareceDireccion(t) else { return false }
        let letras = t.filter { $0.isLetter }
        let todoMayusculas = !letras.isEmpty && letras == letras.uppercased() && letras != letras.lowercased()
        let conMayuscula = partes.filter { $0.first?.isUppercase == true }.count
        return todoMayusculas || conMayuscula * 2 >= partes.count + 1      // la mayoría con mayúscula
    }
}

// MARK: - Lo que ha visto la app (filas para la ventana del enlace)

struct FilasVistoEnVideo: View {
    let video: DatosVideoTikTok
    @State private var verTranscripcion = false

    var body: some View {
        if let e = video.etiqueta {
            VStack(alignment: .leading, spacing: 2) {
                Label(e.nombre, systemImage: "mappin.circle.fill")
                    .font(.subheadline.weight(.semibold))
                Text(e.esCiudad
                     ? "Etiqueta de ubicación (solo dice la ciudad o la zona)"
                     : (e.direccion.isEmpty ? "Etiqueta de ubicación" : e.direccion))
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
            }
        }
        if !video.textosEnPantalla.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Label("Texto en pantalla", systemImage: "textformat")
                    .font(.caption.bold())
                    .foregroundStyle(Tema.tintaSuave)
                Text(video.textosEnPantalla.map { $0.replacingOccurrences(of: "\n", with: " ") }.joined(separator: " · "))
                    .font(.caption)
                    .lineLimit(6)
            }
        }
        if !video.transcripcion.isEmpty {
            DisclosureGroup(isExpanded: $verTranscripcion) {
                Text(video.transcripcion)
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
            } label: {
                Label("Lo que se dice", systemImage: "waveform")
                    .font(.caption.bold())
                    .foregroundStyle(Tema.tintaSuave)
            }
        }
        if video.etiqueta == nil && video.textosEnPantalla.isEmpty && video.transcripcion.isEmpty {
            Text("Este vídeo no tiene etiqueta de ubicación, ni texto puesto con TikTok, ni subtítulos: solo se ha podido leer la descripción.")
                .font(.caption)
                .foregroundStyle(Tema.tintaSuave)
        }
    }
}
