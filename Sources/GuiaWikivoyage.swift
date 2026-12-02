import SwiftUI

// ============================================================================
// GUÍA DEL DESTINO (Wikivoyage: libre, gratis y sin clave)
//  · "Del aeropuerto al centro": la parte de Llegar › En avión.
//  · "Qué ver": los sitios de la sección Ver, para pasarlos a vuestras ideas.
//  · "Qué comer": la cocina local, los platos típicos y dónde comer y beber
//    (secciones Comer y Beber), también para pasarlos a vuestras ideas.
// Primero se busca en español; si falta algo, se completa con la versión inglesa.
// Se guarda en el iPhone dos semanas.
// ============================================================================

struct GuiaDestino: Codable, Equatable {
    var titulo: String = ""
    var url: String = ""
    var llegar: String = ""
    var llegarEnIngles = false
    var ver: [String] = []
    var verEnIngles = false
    var consultadaEn: Date = Date()
    // Qué comer y beber. Opcionales: así se siguen leyendo las guías guardadas antes de
    // existir (y si faltan, la guía se vuelve a pedir una vez para completarla).
    var cocina: String? = nil               // la cocina local, en pocas líneas
    var platos: [String]? = nil             // platos y bebidas típicos (en negrita en Comer)
    var comer: [String]? = nil              // restaurantes de la sección Comer
    var beber: [String]? = nil              // bares, cafés… de la sección Beber
    var comidaEnIngles: Bool? = nil
    // Recuerdos y productos típicos (negritas de la sección Comprar), para Regalos
    // (RegalosTipicos.swift). Opcional por lo mismo: si falta, la guía se pide otra vez.
    var comprar: [String]? = nil
}

@MainActor
final class ServicioGuias: ObservableObject {
    static let compartido = ServicioGuias()

    @Published private(set) var guias: [String: GuiaDestino] = [:]       // por destino (normalizado)
    @Published private(set) var consultando: Set<String> = []
    @Published private(set) var sinGuia: Set<String> = []
    private var fallidaEn: [String: Date] = [:]
    private let claveCache = "escapadas_guias_wikivoyage_v1"

    init() {
        if let datos = UserDefaults.standard.data(forKey: claveCache),
           let guardadas = try? JSONDecoder().decode([String: GuiaDestino].self, from: datos) {
            guias = guardadas
        }
    }

    static func clave(_ destino: String) -> String {
        HorarioOSM.normalizar(destino)
    }

    func guia(_ destino: String) -> GuiaDestino? {
        guias[Self.clave(destino)]
    }

    func cargar(destino: String, forzar: Bool = false) async {
        let c = Self.clave(destino)
        guard !c.isEmpty, !consultando.contains(c) else { return }
        // (Una guía guardada antes de existir «Qué comer» no tiene `platos`, ni `comprar` una de antes
        // de los regalos típicos: se vuelve a pedir.)
        if !forzar, let g = guias[c], g.platos != nil, g.comprar != nil, Date().timeIntervalSince(g.consultadaEn) < 14 * 24 * 3600 { return }
        if !forzar, let f = fallidaEn[c], Date().timeIntervalSince(f) < 3600 { return }

        consultando.insert(c)
        var guia = GuiaDestino()
        var tituloIngles: String? = nil

        if let es = await Wikivoyage.pagina(idioma: "es", titulo: destino) {
            guia.titulo = es.titulo
            guia.url = Wikivoyage.direccion(idioma: "es", titulo: es.titulo)
            guia.llegar = Wikivoyage.textoAeropuerto(es.extracto, idioma: "es")
            guia.ver = Wikivoyage.sitios(es.wikitext, idioma: "es")
            tituloIngles = es.tituloIngles
            // Qué comer y beber.
            guia.platos = Wikivoyage.platos(es.wikitext, idioma: "es")
            guia.comer = Wikivoyage.dondeComer(es.wikitext, idioma: "es")
            guia.beber = Wikivoyage.dondeBeber(es.wikitext, idioma: "es")
            guia.cocina = Wikivoyage.textoCocina(es.extracto, idioma: "es", sinLineasDe: guia.comer ?? [])
            // Recuerdos típicos (solo en español: en inglés casi siempre son tiendas y calles).
            guia.comprar = Wikivoyage.queComprar(es.wikitext)
        }
        // Con menos de 3 nombres de comida en español, se completa también con la versión inglesa.
        let pocaComida = (guia.platos ?? []).count + (guia.comer ?? []).count + (guia.beber ?? []).count < 3
        if guia.llegar.isEmpty || guia.ver.count < 3 || pocaComida {
            if let en = await Wikivoyage.pagina(idioma: "en", titulo: tituloIngles ?? destino) {
                if guia.llegar.isEmpty {
                    guia.llegar = Wikivoyage.textoAeropuerto(en.extracto, idioma: "en")
                    guia.llegarEnIngles = !guia.llegar.isEmpty
                }
                let sitiosIngles = Wikivoyage.sitios(en.wikitext, idioma: "en")
                if guia.ver.count < 3 && sitiosIngles.count > guia.ver.count {
                    guia.ver = sitiosIngles
                    guia.verEnIngles = true
                }
                if guia.titulo.isEmpty {
                    guia.titulo = en.titulo
                    guia.url = Wikivoyage.direccion(idioma: "en", titulo: en.titulo)
                }
                // Qué comer y beber: todo en inglés si en español casi no había nada.
                if pocaComida {
                    let platosIngles = Wikivoyage.platos(en.wikitext, idioma: "en")
                    let comerIngles = Wikivoyage.dondeComer(en.wikitext, idioma: "en")
                    let beberIngles = Wikivoyage.dondeBeber(en.wikitext, idioma: "en")
                    let antes = (guia.platos ?? []).count + (guia.comer ?? []).count + (guia.beber ?? []).count
                    if platosIngles.count + comerIngles.count + beberIngles.count > antes {
                        guia.platos = platosIngles
                        guia.comer = comerIngles
                        guia.beber = beberIngles
                        guia.cocina = Wikivoyage.textoCocina(en.extracto, idioma: "en", sinLineasDe: comerIngles)
                        guia.comidaEnIngles = true
                    }
                }
            }
        }
        consultando.remove(c)
        // Ya consultado (aunque no haya nada de comida): así no se vuelve a pedir cada vez.
        if guia.platos == nil { guia.platos = [] }
        if guia.comprar == nil { guia.comprar = [] }

        let sinComida = (guia.platos ?? []).isEmpty && (guia.comer ?? []).isEmpty && (guia.beber ?? []).isEmpty
        guard !guia.titulo.isEmpty, !(guia.llegar.isEmpty && guia.ver.isEmpty && sinComida) else {
            sinGuia.insert(c)
            fallidaEn[c] = Date()
            return
        }
        guia.consultadaEn = Date()
        guias[c] = guia
        sinGuia.remove(c)
        if let datos = try? JSONEncoder().encode(guias) {
            UserDefaults.standard.set(datos, forKey: claveCache)
        }
    }
}

enum Wikivoyage {
    struct Pagina {
        let titulo: String
        let extracto: String                // texto plano con los títulos "== Llegar =="
        let wikitext: String
        let tituloIngles: String?
    }

    private struct Seccion {
        let nivel: Int
        let titulo: String
        var texto: String
    }

    static func direccion(idioma: String, titulo: String) -> String {
        let t = titulo.replacingOccurrences(of: " ", with: "_")
        let codificado = t.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? t
        return "https://\(idioma).wikivoyage.org/wiki/\(codificado)"
    }

    private static func pedirJSON(_ idioma: String, _ parametros: [String: String]) async -> [String: Any]? {
        var c = URLComponents(string: "https://\(idioma).wikivoyage.org/w/api.php")
        var items = [URLQueryItem(name: "format", value: "json")]
        for (k, v) in parametros.sorted(by: { $0.key < $1.key }) {
            items.append(URLQueryItem(name: k, value: v))
        }
        c?.queryItems = items
        guard let url = c?.url else { return nil }
        var peticion = URLRequest(url: url)
        peticion.timeoutInterval = 15
        peticion.setValue("NuestrasEscapadas/1.0 (app privada para iOS)", forHTTPHeaderField: "User-Agent")
        guard let resultado = try? await URLSession.shared.data(for: peticion),
              (resultado.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return (try? JSONSerialization.jsonObject(with: resultado.0)) as? [String: Any]
    }

    /// Página del destino (si no existe con ese nombre, la primera que encuentre el buscador).
    static func pagina(idioma: String, titulo: String) async -> Pagina? {
        var nombre = titulo.recortado
        guard !nombre.isEmpty else { return nil }

        for intento in 0..<2 {
            let json = await pedirJSON(idioma, [
                "action": "query", "prop": "extracts|langlinks", "explaintext": "1",
                "exsectionformat": "wiki", "lllang": "en", "redirects": "1", "titles": nombre
            ])
            let paginas = (json?["query"] as? [String: Any])?["pages"] as? [String: Any]
            if let p = paginas?.values.first as? [String: Any], p["missing"] == nil,
               let extracto = p["extract"] as? String, !extracto.isEmpty {
                let tituloReal = (p["title"] as? String) ?? nombre
                let ingles = ((p["langlinks"] as? [[String: Any]])?.first)?["*"] as? String
                let parse = await pedirJSON(idioma, ["action": "parse", "prop": "wikitext", "redirects": "1", "page": tituloReal])
                let wikitext = ((parse?["parse"] as? [String: Any])?["wikitext"] as? [String: Any])?["*"] as? String ?? ""
                return Pagina(titulo: tituloReal, extracto: extracto, wikitext: wikitext, tituloIngles: ingles)
            }
            // No existe con ese nombre: se prueba con lo primero que dé el buscador.
            guard intento == 0 else { break }
            let busqueda = await pedirJSON(idioma, ["action": "query", "list": "search", "srlimit": "1", "srsearch": nombre])
            guard let primero = ((busqueda?["query"] as? [String: Any])?["search"] as? [[String: Any]])?.first,
                  let otro = primero["title"] as? String, otro != nombre else { break }
            nombre = otro
        }
        return nil
    }

    // MARK: Del aeropuerto al centro

    private static func secciones(_ extracto: String) -> [Seccion] {
        var lista = [Seccion(nivel: 1, titulo: "", texto: "")]
        for linea in extracto.components(separatedBy: "\n") {
            let l = linea.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("=="), l.hasSuffix("=="), l.count > 4 {
                let nivel = l.prefix(while: { $0 == "=" }).count
                let titulo = l.trimmingCharacters(in: CharacterSet(charactersIn: "= ")).trimmingCharacters(in: .whitespaces)
                lista.append(Seccion(nivel: nivel, titulo: titulo, texto: ""))
            } else if !l.isEmpty {
                let ultimo = lista.count - 1
                lista[ultimo].texto += (lista[ultimo].texto.isEmpty ? "" : "\n") + l
            }
        }
        return lista
    }

    static func textoAeropuerto(_ extracto: String, idioma: String) -> String {
        let todas = secciones(extracto)
        let titulosLlegar = idioma == "es" ? ["llegar", "como llegar", "cómo llegar"] : ["get in"]
        guard let inicio = todas.firstIndex(where: { $0.nivel == 2 && titulosLlegar.contains($0.titulo.lowercased()) }) else { return "" }
        var bloque = [todas[inicio]]
        var j = inicio + 1
        while j < todas.count && todas[j].nivel > 2 {
            bloque.append(todas[j])
            j += 1
        }

        let pistas = idioma == "es" ? ["avión", "avion", "aeropuerto", "aéreo", "aire"] : ["by plane", "by air", "airport"]
        var partes: [String] = []
        if let k = bloque.indices.dropFirst().first(where: { i in
            let t = bloque[i].titulo.lowercased()
            return pistas.contains(where: { t.contains($0) })
        }) {
            partes.append(bloque[k].texto)
            var h = k + 1
            while h < bloque.count && bloque[h].nivel > bloque[k].nivel {
                partes.append(bloque[h].texto)
                h += 1
            }
        } else if bloque[0].texto.lowercased().contains(idioma == "es" ? "aeropuerto" : "airport") {
            partes.append(bloque[0].texto)
        }
        let texto = partes.filter { !$0.isEmpty }.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return String(texto.prefix(1500))
    }

    // MARK: Qué ver

    /// Subapartados que son categorías y no sitios.
    private static let categorias: Set<String> = [
        "iglesias", "monumentos", "museos", "palacios", "parques", "teatros", "arquitectura", "barrios",
        "plazas", "jardines", "miradores", "edificios", "galerias", "castillos", "playas", "otros",
        "alrededores", "museums", "churches", "parks", "monuments", "squares", "galleries", "palaces",
        "gardens", "viewpoints", "others", "beaches", "architecture", "sightseeing passes"
    ]

    static func sitios(_ wikitext: String, idioma: String) -> [String] {
        let titulos = idioma == "es" ? ["Ver", "Qué ver", "Que ver", "Lugares de interés"] : ["See"]
        let patronInicio = "(?mi)^==\\s*(?:" + titulos.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|") + ")\\s*==\\s*$"
        guard let inicio = wikitext.range(of: patronInicio, options: .regularExpression) else { return [] }
        let resto = wikitext[inicio.upperBound...]
        let fin = resto.range(of: "(?m)^==[^=]", options: .regularExpression)?.lowerBound ?? resto.endIndex
        let seccion = String(resto[..<fin])

        var nombres: [String] = []
        func anadir(_ bruto: String) {
            let n = limpiar(bruto)
            guard n.count >= 3, n.count <= 60, !n.lowercased().contains("http") else { return }
            let clave = HorarioOSM.normalizar(n)
            guard !categorias.contains(clave), !clave.contains(" pass") else { return }    // "Museos", "City Pass"…
            if !nombres.contains(where: { HorarioOSM.normalizar($0) == clave }) { nombres.append(n) }
        }
        // 1) Fichas de sitios: {{see | name=Coliseo | …}} o {{ver | nombre=… }}
        for n in coincidencias("\\|\\s*(?:name|nombre)\\s*=\\s*([^|\\n}]+)", en: seccion) { anadir(n) }
        // 2) Subapartados: === Castillo de Praga ===
        for n in coincidencias("(?m)^===+\\s*([^=\\n]+?)\\s*===+\\s*$", en: seccion) { anadir(n) }
        // 3) Nombres en negrita: '''Puente de Carlos'''
        for n in coincidencias("'''([^'\\n]{3,60})'''", en: seccion) { anadir(n) }
        return Array(nombres.prefix(15))
    }

    private static func coincidencias(_ patron: String, en texto: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: patron) else { return [] }
        let rango = NSRange(texto.startIndex..., in: texto)
        return regex.matches(in: texto, range: rango).compactMap { m in
            guard m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: texto) else { return nil }
            return String(texto[r])
        }
    }

    private static func limpiar(_ bruto: String) -> String {
        var t = bruto
        t = t.replacingOccurrences(of: "\\[\\[[^\\]|]*\\|([^\\]]*)\\]\\]", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\[\\[([^\\]]*)\\]\\]", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\{\\{[^}]*\\}\\}", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "'''", with: "").replacingOccurrences(of: "''", with: "")
        return t.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,:;")))
    }
}

// MARK: Qué comer y beber

extension Wikivoyage {
    /// Subapartados de Comer y Beber que son categorías (precios, tipos de local…) y no sitios.
    private static let categoriasComida: Set<String> = [
        "economico", "economicos", "barato", "baratos", "precio medio", "precios medios", "medio",
        "intermedio", "moderado", "caro", "caros", "lujo", "de lujo", "gama alta", "derrochar",
        "restaurantes", "bares", "cafes", "cafeterias", "pubs", "discotecas", "vida nocturna",
        "comida rapida", "mercados", "vegetariano", "vegetarianos", "heladerias", "cervecerias",
        "budget", "mid range", "midrange", "splurge", "cafe", "bars", "clubs", "nightlife",
        "fast food", "markets", "vegetarian", "breweries", "wine bars", "coffee", "nota", "note"
    ]

    /// Títulos de la sección Comer y de la sección Beber, según el idioma.
    private static func titulosComer(_ idioma: String) -> [String] {
        idioma == "es" ? ["Comer", "Gastronomía", "Gastronomia", "Dónde comer", "Donde comer"] : ["Eat"]
    }

    private static func titulosBeber(_ idioma: String) -> [String] {
        idioma == "es" ? ["Beber", "Beber y salir", "Salir", "Vida nocturna", "Dónde beber", "Donde beber"] : ["Drink"]
    }

    /// Wikitext de la sección (== Comer ==) hasta la siguiente sección del mismo nivel.
    private static func seccionWikitext(_ wikitext: String, titulos: [String]) -> String? {
        let patronInicio = "(?mi)^==\\s*(?:" + titulos.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|") + ")\\s*==\\s*$"
        guard let inicio = wikitext.range(of: patronInicio, options: .regularExpression) else { return nil }
        let resto = wikitext[inicio.upperBound...]
        let fin = resto.range(of: "(?m)^==[^=]", options: .regularExpression)?.lowerBound ?? resto.endIndex
        return String(resto[..<fin])
    }

    /// Nombres limpios, sin repetir y sin categorías (como mucho `maximo`).
    private static func nombresLimpios(_ brutos: [String], largoMaximo: Int, maximo: Int) -> [String] {
        var lista: [String] = []
        for bruto in brutos {
            let n = limpiar(bruto)
            guard n.count >= 3, n.count <= largoMaximo, !n.lowercased().contains("http") else { continue }
            let clave = HorarioOSM.normalizar(n)
            guard !categorias.contains(clave), !categoriasComida.contains(clave) else { continue }
            if !lista.contains(where: { HorarioOSM.normalizar($0) == clave }) { lista.append(n) }
        }
        return Array(lista.prefix(maximo))
    }

    /// Platos y bebidas típicos: en Wikivoyage suelen ir en negrita dentro de Comer ('''goulash''').
    static func platos(_ wikitext: String, idioma: String) -> [String] {
        guard let seccion = seccionWikitext(wikitext, titulos: titulosComer(idioma)) else { return [] }
        // Solo las negritas que no están dentro de una ficha de restaurante ({{eat|…}}).
        let sinFichas = seccion.replacingOccurrences(of: "\\{\\{[^}]*\\}\\}", with: "", options: .regularExpression)
        return nombresLimpios(coincidencias("'''([^'\\n]{3,40})'''", en: sinFichas), largoMaximo: 40, maximo: 12)
    }

    /// Restaurantes de la sección Comer (fichas {{eat | name=…}} o {{comer | nombre=…}}).
    static func dondeComer(_ wikitext: String, idioma: String) -> [String] {
        guard let seccion = seccionWikitext(wikitext, titulos: titulosComer(idioma)) else { return [] }
        return nombresLimpios(coincidencias("\\|\\s*(?:name|nombre)\\s*=\\s*([^|\\n}]+)", en: seccion), largoMaximo: 60, maximo: 12)
    }

    /// Bares, cafés y sitios para salir de la sección Beber.
    static func dondeBeber(_ wikitext: String, idioma: String) -> [String] {
        guard let seccion = seccionWikitext(wikitext, titulos: titulosBeber(idioma)) else { return [] }
        let fichas = coincidencias("\\|\\s*(?:name|nombre)\\s*=\\s*([^|\\n}]+)", en: seccion)
        let negritas = coincidencias("'''([^'\\n]{3,60})'''", en: seccion)
        return nombresLimpios(fichas + negritas, largoMaximo: 60, maximo: 10)
    }

    /// La cocina local en pocas líneas: el principio de la sección Comer, sin las líneas
    /// de restaurantes (`sinLineasDe`: sus nombres) ni las de teléfonos y enlaces.
    static func textoCocina(_ extracto: String, idioma: String, sinLineasDe restaurantes: [String]) -> String {
        let titulos = titulosComer(idioma).map { $0.lowercased() }
        guard let seccion = secciones(extracto).first(where: { $0.nivel == 2 && titulos.contains($0.titulo.lowercased()) })
        else { return "" }
        let nombres = restaurantes.map { HorarioOSM.normalizar($0) }.filter { $0.count >= 4 }
        let parrafos = seccion.texto.components(separatedBy: "\n").filter { linea in
            // Párrafos de verdad: largos, sin teléfonos ni enlaces y sin nombres de restaurantes.
            guard linea.count >= 80, !linea.contains("☏"), !linea.lowercased().contains("http") else { return false }
            let normalizada = HorarioOSM.normalizar(linea)
            return !nombres.contains { normalizada.contains($0) }
        }.prefix(2)
        return String(parrafos.joined(separator: "\n\n").prefix(600))
    }
}

// MARK: Qué comprar (recuerdos típicos, para Regalos)

extension Wikivoyage {
    /// Palabras de sitios (mercados, calles, tiendas…): esas negritas no son cosas que comprar.
    private static let palabrasDeSitio = [
        "mercad", "feria", "tienda", "calle", "plaza", "barrio", "centro", "confiter", "pasteler",
        "galeri", "avenida", " rua ", " via ", "zoco", "bazar", "rastro", "mall", "market", "street",
        "shop", "store", "souk", "outlet", "almacen", "boutique"
    ]

    /// Recuerdos y productos típicos: las negritas de la sección Comprar (fuera de las fichas de
    /// tiendas), sin las que son sitios. Solo en español (en inglés casi siempre son tiendas).
    static func queComprar(_ wikitext: String) -> [String] {
        let titulos = ["Comprar", "Compras", "De compras", "Qué comprar", "Que comprar"]
        guard let seccion = seccionWikitext(wikitext, titulos: titulos) else { return [] }
        let sinFichas = seccion.replacingOccurrences(of: "\\{\\{[^}]*\\}\\}", with: "", options: .regularExpression)
        let candidatos = coincidencias("'''([^'\\n]{3,40})'''", en: sinFichas).filter { bruto in
            let n = " " + HorarioOSM.normalizar(limpiar(bruto)) + " "
            return !bruto.contains(",") && !palabrasDeSitio.contains { n.contains($0) }
        }
        return nombresLimpios(candidatos, largoMaximo: 40, maximo: 8)
    }
}

// ============================================================================
// SECCIÓN DE LA PESTAÑA LISTA
// ============================================================================

struct SeccionGuiaDestino: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @ObservedObject private var servicio = ServicioGuias.compartido
    let escapada: Escapada

    @State private var abierta = false

    var body: some View {
        let destino = escapada.destino.recortado
        if !destino.isEmpty {
            let clave = ServicioGuias.clave(destino)
            Section {
                DisclosureGroup(isExpanded: $abierta) {
                    if let g = servicio.guia(destino) {
                        contenido(g)
                    } else if servicio.consultando.contains(clave) {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Buscando la guía en Wikivoyage…")
                                .font(.caption)
                                .foregroundStyle(Tema.tintaSuave)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(servicio.sinGuia.contains(clave)
                                 ? "No hay guía de «\(destino)» en Wikivoyage."
                                 : "La guía aún no se ha cargado.")
                                .font(.caption)
                                .foregroundStyle(Tema.tintaSuave)
                            Button("Buscar otra vez") {
                                Task { await servicio.cargar(destino: destino, forzar: true) }
                            }
                            .font(.caption.bold())
                            .buttonStyle(.borderless)
                        }
                    }
                } label: {
                    HStack(spacing: 12) {
                        Text("📖")
                            .font(.title2)
                            .cajaEscalable(44, relativoA: .title2)
                            .background(Tema.caja, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Guía de \(destino)")
                                .font(.titular(.headline))
                                .foregroundStyle(Tema.tinta)
                            Text("Del aeropuerto al centro, qué ver y qué comer · Wikivoyage")
                                .font(.caption)
                                .foregroundStyle(Tema.tintaSuave)
                                .lineLimit(1)
                        }
                    }
                }
            } header: {
                // «El destino» va en la ficha del país; si no sale (viajes por España), aquí.
                if !SeccionFichaPais.seVe(escapada) {
                    CabeceraSeccion(titulo: "El destino")
                }
            } footer: {
                if abierta {
                    Text("Textos de Wikivoyage (licencia CC BY-SA), escritos por viajeros: pueden no estar al día.")
                }
            }
            .task(id: clave) {
                if !escapada.yaVivida {
                    await servicio.cargar(destino: destino)
                }
            }
            .onChange(of: abierta) { _, ahora in
                if ahora { Task { await servicio.cargar(destino: destino) } }
            }
        }
    }

    @ViewBuilder
    private func contenido(_ g: GuiaDestino) -> some View {
        if !g.llegar.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("✈️ Del aeropuerto al centro\(g.llegarEnIngles ? " (en inglés)" : "")")
                    .font(.caption.bold())
                    .foregroundStyle(Tema.tintaSuave)
                Text(g.llegar)
                    .font(.caption)
                    .lineLimit(14)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .padding(.vertical, 2)
        }

        if !g.ver.isEmpty {
            Text("📍 Qué ver\(g.verEnIngles ? " (nombres en inglés)" : "") · toca + para pasarlo a vuestras ideas")
                .font(.caption.bold())
                .foregroundStyle(Tema.tintaSuave)
            ForEach(g.ver, id: \.self) { sitio in
                let yaEsta = estaEnIdeas(sitio)
                HStack {
                    Text(sitio)
                        .font(.subheadline)
                    Spacer()
                    Button {
                        if !yaEsta { anadirIdea(sitio) }
                    } label: {
                        Image(systemName: yaEsta ? "checkmark.circle.fill" : "plus.circle")
                            .foregroundStyle(yaEsta ? Tema.salvia : Tema.coral)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }

        // Qué comer y beber (secciones Comer y Beber de Wikivoyage).
        let enIngles = g.comidaEnIngles == true ? " (en inglés)" : ""
        if let cocina = g.cocina, !cocina.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("🥘 La cocina de aquí\(enIngles)")
                    .font(.caption.bold())
                    .foregroundStyle(Tema.tintaSuave)
                Text(cocina)
                    .font(.caption)
                    .lineLimit(10)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .padding(.vertical, 2)
        }
        listaParaIdeas("😋 Platos típicos\(enIngles) · toca + para probarlo", nombres: g.platos ?? [], textoIdea: { "😋 Probar \($0)" })
        listaParaIdeas("🍽️ Dónde comer\(enIngles)", nombres: g.comer ?? [], textoIdea: { "🍽️ Comer en \($0)" })
        listaParaIdeas("🍷 Dónde tomar algo\(enIngles)", nombres: g.beber ?? [], textoIdea: { "🍷 Tomar algo en \($0)" })

        if let url = URL(string: g.url) {
            Link(destination: url) {
                Label("Abrir la guía completa en Wikivoyage", systemImage: "safari")
                    .font(.subheadline)
            }
        }
    }

    /// Título y una fila por nombre, con + para pasarlo a vuestras ideas (✓ si ya está).
    @ViewBuilder
    private func listaParaIdeas(_ titulo: String, nombres: [String], textoIdea: @escaping (String) -> String) -> some View {
        if !nombres.isEmpty {
            Text(titulo)
                .font(.caption.bold())
                .foregroundStyle(Tema.tintaSuave)
            ForEach(nombres, id: \.self) { nombre in
                let yaEsta = estaEnIdeas(nombre)
                HStack {
                    Text(nombre)
                        .font(.subheadline)
                    Spacer()
                    Button {
                        if !yaEsta { anadirIdea(texto: textoIdea(nombre)) }
                    } label: {
                        Image(systemName: yaEsta ? "checkmark.circle.fill" : "plus.circle")
                            .foregroundStyle(yaEsta ? Tema.salvia : Tema.coral)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    private func estaEnIdeas(_ sitio: String) -> Bool {
        let s = HorarioOSM.normalizar(sitio)
        return almacen.ideasDe(escapada.id).contains { HorarioOSM.normalizar($0.texto).contains(s) }
    }

    private func anadirIdea(_ sitio: String) {
        var idea = Idea()
        idea.escapadaId = escapada.id
        idea.texto = "📍 \(sitio)"
        idea.autorId = sesion.miId
        almacen.guardar(idea, en: .ideas)
    }

    /// Como `anadirIdea`, pero con el texto ya completo («😋 Probar goulash»).
    private func anadirIdea(texto: String) {
        var idea = Idea()
        idea.escapadaId = escapada.id
        idea.texto = texto
        idea.autorId = sesion.miId
        almacen.guardar(idea, en: .ideas)
    }
}
