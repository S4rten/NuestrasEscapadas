import SwiftUI
import UIKit
import ImageIO
import CryptoKit

// ============================================================================
// PORTADAS: la foto del destino en las tarjetas («revista de viajes», como la web).
//  · La foto representativa del destino en Wikidata (la de la ficha de Wikipedia).
//    Si es un mapa, una bandera, un escudo o un collage, la foto principal del
//    artículo y, si tampoco sirve, el banner de Wikivoyage.
//  · Gratis y sin clave: solo se envía el nombre del destino (y el del país, para
//    los nombres repetidos, como «Mérida (España)»).
//  · Las sorpresas que aún no puedes ver nunca piden foto: se adivinaría el destino.
//  · La foto, ya reducida, se guarda en la caché del iPhone y se ve sin conexión.
//    Si un destino no tiene foto, se vuelve a probar a la semana.
//  · Las fotos son de Wikimedia Commons (licencias libres).
// ============================================================================

@MainActor
final class ServicioPortadas: ObservableObject {
    static let compartido = ServicioPortadas()

    /// Sube cada vez que llega una foto, para que las portadas se vuelvan a dibujar.
    @Published private(set) var version = 0

    private let memoria: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 60 * 1024 * 1024
        return cache
    }()
    private var enCurso: Set<String> = []
    private var fallidoEn: [String: Date] = [:]
    /// Destinos sin foto buena -> cuándo se miró (segundos desde 1970).
    private var sinFoto: [String: Double]
    /// Archivo de Wikimedia Commons de cada foto, para el crédito («Foto: Wikimedia Commons»).
    private var archivos: [String: String]

    private static let claveSinFoto = "escapadas_portadas_sinfoto_v1"
    private static let claveArchivos = "escapadas_portadas_archivos_v1"

    private init() {
        sinFoto = UserDefaults.standard.dictionary(forKey: Self.claveSinFoto) as? [String: Double] ?? [:]
        archivos = UserDefaults.standard.dictionary(forKey: Self.claveArchivos) as? [String: String] ?? [:]
    }

    /// "Roma, Italia" + "IT" -> "roma|IT". Vacía si no hay destino.
    nonisolated static func clave(destino: String, pais: String) -> String {
        let titulo = tituloBusqueda(destino)
        guard !titulo.isEmpty else { return "" }
        return "\(titulo.lowercased())|\(pais.uppercased())"
    }

    /// Lo que va antes de la coma: "Roma, Italia" -> "Roma".
    nonisolated static func tituloBusqueda(_ destino: String) -> String {
        let primero = destino.split(separator: ",", maxSplits: 1).first.map { String($0) } ?? ""
        return primero.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// La foto ya preparada, o nil si aún no ha llegado (o no hay).
    func imagen(destino: String, pais: String) -> UIImage? {
        let clave = Self.clave(destino: destino, pais: pais)
        guard !clave.isEmpty else { return nil }
        return memoria.object(forKey: clave as NSString)
    }

    /// El archivo de Commons de la foto (nil si aún no hay foto, o si se bajó antes de guardarlo).
    func archivo(destino: String, pais: String) -> String? {
        let clave = Self.clave(destino: destino, pais: pais)
        guard !clave.isEmpty else { return nil }
        return archivos[clave]
    }

    /// Página de la foto en Wikimedia Commons, con su autor y su licencia.
    nonisolated static func paginaFoto(_ archivo: String) -> URL? {
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = "commons.wikimedia.org"
        comps.path = "/wiki/File:" + archivo.replacingOccurrences(of: " ", with: "_")
        return comps.url
    }

    /// Busca la foto: primero en el iPhone y, si no está, en Wikipedia.
    func cargar(destino: String, pais: String) async {
        let clave = Self.clave(destino: destino, pais: pais)
        guard !clave.isEmpty,
              memoria.object(forKey: clave as NSString) == nil,
              !enCurso.contains(clave) else { return }
        enCurso.insert(clave)
        defer { enCurso.remove(clave) }

        // 1) Ya descargada otra vez (también sin conexión).
        if let datos = ArchivoPortadas.leer(clave: clave), let guardada = UIImage(data: datos) {
            let lista = await guardada.byPreparingForDisplay() ?? guardada
            poner(lista, clave: clave)
            return
        }

        // 2) Sin foto hace menos de una semana, o falló hace menos de 10 minutos: no se insiste.
        if let mirado = sinFoto[clave], Date().timeIntervalSince1970 - mirado < 7 * 86_400 { return }
        if let fallo = fallidoEn[clave], Date().timeIntervalSince(fallo) < 600 { return }

        // 3) Wikipedia y Wikidata.
        do {
            guard let archivo = try await BuscadorPortadas.archivo(titulo: Self.tituloBusqueda(destino), pais: pais) else {
                sinFoto[clave] = Date().timeIntervalSince1970
                UserDefaults.standard.set(sinFoto, forKey: Self.claveSinFoto)
                return
            }
            guard let descargada = try await BuscadorPortadas.descargar(archivo: archivo),
                  let reducida = await ArchivoPortadas.reducir(descargada),
                  let imagen = UIImage(data: reducida) else {
                if !Task.isCancelled { fallidoEn[clave] = Date() }
                return
            }
            ArchivoPortadas.guardar(reducida, clave: clave)
            archivos[clave] = archivo
            UserDefaults.standard.set(archivos, forKey: Self.claveArchivos)
            if sinFoto.removeValue(forKey: clave) != nil {
                UserDefaults.standard.set(sinFoto, forKey: Self.claveSinFoto)
            }
            let lista = await imagen.byPreparingForDisplay() ?? imagen
            poner(lista, clave: clave)
        } catch {
            // Cancelada porque la tarjeta ha desaparecido de la pantalla: no cuenta como fallo.
            if !Task.isCancelled { fallidoEn[clave] = Date() }
        }
    }

    private func poner(_ imagen: UIImage, clave: String) {
        let coste = imagen.cgImage.map { $0.bytesPerRow * $0.height } ?? 1_000_000
        memoria.setObject(imagen, forKey: clave as NSString, cost: coste)
        version += 1
    }
}

// MARK: - Búsqueda en Wikipedia y Wikidata

enum BuscadorPortadas {
    private static let agente = "NuestrasEscapadas/1.0 (app privada para iOS)"

    /// Mapas, banderas, escudos, collages, fotos de satélite…: no sirven de portada.
    private static let malas = try? NSRegularExpression(
        pattern: #"\.svg$|\.gif$|\.tiff?$|flag|bandera|escudo|coat[ _]of[ _]arms|wappen|blason|(^|[\s_.(-])(map|mapa|plano|karte)([\s_.)-]|$)|locator|location|localizaci|collage|montage|montaje|mosaic|satellite|sat[eé]lite|esa\d|nasa|logo|emblem|sello|seal[ _.]"#,
        options: [.caseInsensitive]
    )

    static func esMala(_ archivo: String) -> Bool {
        guard let regex = malas else { return false }
        let rango = NSRange(archivo.startIndex..<archivo.endIndex, in: archivo)
        return regex.firstMatch(in: archivo, options: [], range: rango) != nil
    }

    /// El archivo de la foto en Wikimedia Commons ("Colosseo 2020.jpg"), o nil si no hay ninguna buena.
    static func archivo(titulo: String, pais: String) async throws -> String? {
        guard !titulo.isEmpty else { return nil }
        let nombrePais: String? = pais.isEmpty ? nil : Locale(identifier: "es_ES").localizedString(forRegionCode: pais.uppercased())
        var titulos = [titulo]
        if let nombrePais {
            titulos.append("\(titulo) (\(nombrePais))")
        }

        var comps = URLComponents(string: "https://es.wikipedia.org/w/api.php")
        comps?.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "formatversion", value: "2"),
            URLQueryItem(name: "redirects", value: "1"),
            URLQueryItem(name: "titles", value: titulos.joined(separator: "|")),
            URLQueryItem(name: "prop", value: "pageprops|pageimages"),
            URLQueryItem(name: "ppprop", value: "wikibase_item|disambiguation"),
            URLQueryItem(name: "piprop", value: "name")
        ]
        guard let url = comps?.url else { return nil }
        let respuesta = try await pedirJSON(url)
        let consulta = respuesta["query"] as? [String: Any] ?? [:]

        var normalizados: [String: String] = [:]
        for par in consulta["normalized"] as? [[String: Any]] ?? [] {
            if let de = par["from"] as? String, let a = par["to"] as? String {
                normalizados[de] = a
            }
        }
        var redirecciones: [String: String] = [:]
        for par in consulta["redirects"] as? [[String: Any]] ?? [] {
            if let de = par["from"] as? String, let a = par["to"] as? String {
                redirecciones[de] = a
            }
        }
        var paginas: [String: [String: Any]] = [:]
        for pagina in consulta["pages"] as? [[String: Any]] ?? [] {
            if let t = pagina["title"] as? String {
                paginas[t] = pagina
            }
        }

        /// La página buena de un título: con su ficha de Wikidata y que no sea de desambiguación.
        func paginaValida(_ t: String) -> (entidad: String, imagen: String?)? {
            let normal = normalizados[t] ?? t
            let destinoFinal = redirecciones[normal] ?? normal
            guard let pagina = paginas[destinoFinal],
                  pagina["missing"] == nil,
                  let props = pagina["pageprops"] as? [String: Any],
                  props["disambiguation"] == nil,
                  let entidad = props["wikibase_item"] as? String else { return nil }
            return (entidad, pagina["pageimage"] as? String)
        }

        var encontrada = paginaValida(titulo)
        if encontrada == nil, let nombrePais {
            encontrada = paginaValida("\(titulo) (\(nombrePais))")
        }
        guard let pagina = encontrada else { return nil }

        var candidatos = try await propiedad(pagina.entidad, codigo: "P18")
        if let imagenPagina = pagina.imagen {
            candidatos.append(imagenPagina.replacingOccurrences(of: "_", with: " "))
        }
        if let buena = candidatos.first(where: { !esMala($0) }) {
            return buena
        }
        let banners = try await propiedad(pagina.entidad, codigo: "P948")
        return banners.first(where: { !esMala($0) })
    }

    /// Valores de una propiedad de Wikidata (P18 = imagen, P948 = banner de Wikivoyage).
    private static func propiedad(_ entidad: String, codigo: String) async throws -> [String] {
        var comps = URLComponents(string: "https://www.wikidata.org/w/api.php")
        comps?.queryItems = [
            URLQueryItem(name: "action", value: "wbgetclaims"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "entity", value: entidad),
            URLQueryItem(name: "property", value: codigo)
        ]
        guard let url = comps?.url else { return [] }
        let respuesta = try await pedirJSON(url)
        let todas = respuesta["claims"] as? [String: Any] ?? [:]
        let reclamaciones = todas[codigo] as? [[String: Any]] ?? []
        let validas = reclamaciones.filter { ($0["rank"] as? String) != "deprecated" }
        let preferidas = validas.filter { ($0["rank"] as? String) == "preferred" }
        let resto = validas.filter { ($0["rank"] as? String) != "preferred" }
        return (preferidas + resto).compactMap { (reclamacion: [String: Any]) -> String? in
            let principal = reclamacion["mainsnak"] as? [String: Any]
            let dato = principal?["datavalue"] as? [String: Any]
            return dato?["value"] as? String
        }
    }

    /// La foto a 1280 px de ancho (o la original, si es más pequeña).
    static func descargar(archivo: String) async throws -> Data? {
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = "commons.wikimedia.org"
        comps.path = "/wiki/Special:FilePath/\(archivo)"
        comps.queryItems = [URLQueryItem(name: "width", value: "1280")]
        guard let url = comps.url else { return nil }
        var peticion = URLRequest(url: url, timeoutInterval: 30)
        peticion.setValue(agente, forHTTPHeaderField: "User-Agent")
        let (datos, respuesta) = try await URLSession.shared.data(for: peticion)
        guard (respuesta as? HTTPURLResponse)?.statusCode == 200, !datos.isEmpty else { return nil }
        return datos
    }

    private static func pedirJSON(_ url: URL) async throws -> [String: Any] {
        var peticion = URLRequest(url: url, timeoutInterval: 15)
        peticion.setValue(agente, forHTTPHeaderField: "User-Agent")
        let (datos, respuesta) = try await URLSession.shared.data(for: peticion)
        guard (respuesta as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        guard let json = try JSONSerialization.jsonObject(with: datos) as? [String: Any] else {
            throw URLError(.cannotParseResponse)
        }
        return json
    }
}

// MARK: - Fotos guardadas en el iPhone (Library/Caches/Portadas)

enum ArchivoPortadas {
    private static var carpeta: URL? {
        guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let url = base.appendingPathComponent("Portadas", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func ruta(_ clave: String) -> URL? {
        let resumen = SHA256.hash(data: Data(clave.utf8)).map { String(format: "%02x", $0) }.joined()
        return carpeta?.appendingPathComponent("\(resumen).jpg")
    }

    static func leer(clave: String) -> Data? {
        guard let url = ruta(clave) else { return nil }
        return try? Data(contentsOf: url)
    }

    static func guardar(_ datos: Data, clave: String) {
        guard let url = ruta(clave) else { return }
        try? datos.write(to: url, options: .atomic)
    }

    /// Reduce la foto a 1200 px como mucho y la vuelve a comprimir (fuera del hilo principal).
    static func reducir(_ datos: Data) async -> Data? {
        await Task.detached(priority: .utility) { () -> Data? in
            let opcionesFuente = [kCGImageSourceShouldCache: false] as CFDictionary
            guard let fuente = CGImageSourceCreateWithData(datos as CFData, opcionesFuente) else { return nil }
            let opciones = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1200
            ] as CFDictionary
            guard let cg = CGImageSourceCreateThumbnailAtIndex(fuente, 0, opciones) else { return nil }
            return UIImage(cgImage: cg).jpegData(compressionQuality: 0.82)
        }.value
    }
}

// MARK: - Portada (la vista)

/// Foto del destino que llena su hueco (el tamaño lo pone quien la usa, con `.frame`).
/// Sin foto, o mientras llega, un degradado propio de cada destino con su emoji.
struct PortadaDestino: View {
    @ObservedObject private var portadas = ServicioPortadas.compartido
    let destino: String
    let pais: String
    let emoji: String
    /// Sorpresa que aún no puedes ver: nunca se pide la foto (se vería el destino).
    var oculta: Bool = false
    var tamanoEmoji: CGFloat = 46
    /// Emoji en la esquina de arriba (para dejar sitio a un título abajo).
    var emojiEnEsquina: Bool = false

    var body: some View {
        let foto = oculta ? nil : portadas.imagen(destino: destino, pais: pais)
        Rectangle()
            .fill(oculta ? Tema.degradadoSorpresa : Tema.degradado(para: destino))
            .overlay {
                if let foto {
                    // La foto sobresale de su hueco (se recorta al dibujarla). Sin esto,
                    // lo que sobresale se quedaría los toques de lo que hay al lado.
                    Image(uiImage: foto)
                        .resizable()
                        .scaledToFill()
                        .allowsHitTesting(false)
                        .transition(.opacity)
                } else {
                    Text(oculta ? "🎁" : emoji)
                        .font(.system(size: tamanoEmoji))
                        .shadow(color: Color.black.opacity(0.15), radius: 6, x: 0, y: 3)
                        .rotationEffect(.degrees(emojiEnEsquina ? -8 : 0))
                        .padding(emojiEnEsquina ? 16 : 0)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: emojiEnEsquina ? .topTrailing : .center)
                }
            }
            .clipped()
            .animation(.easeInOut(duration: 0.35), value: foto != nil)
            .task(id: oculta ? "" : ServicioPortadas.clave(destino: destino, pais: pais)) {
                if oculta { return }
                await portadas.cargar(destino: destino, pais: pais)
            }
            .accessibilityHidden(true)
    }
}

/// «Foto: Wikimedia Commons», con enlace a la página de la foto (autor y licencia), como en la web.
/// Solo sale cuando la foto ya se está viendo.
struct CreditoFoto: View {
    @ObservedObject private var portadas = ServicioPortadas.compartido
    @Environment(\.openURL) private var abrirURL
    let destino: String
    let pais: String

    var body: some View {
        if portadas.imagen(destino: destino, pais: pais) != nil {
            let etiqueta = Text("Foto: Wikimedia Commons")
                .font(.caption2)
                .foregroundStyle(Color.white.opacity(0.8))
                .shadow(color: Color.black.opacity(0.45), radius: 3, x: 0, y: 1)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            if let archivo = portadas.archivo(destino: destino, pais: pais),
               let pagina = ServicioPortadas.paginaFoto(archivo) {
                Button {
                    abrirURL(pagina)
                } label: {
                    etiqueta
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Foto de Wikimedia Commons. Ver el autor y la licencia")
            } else {
                etiqueta
            }
        }
    }
}
