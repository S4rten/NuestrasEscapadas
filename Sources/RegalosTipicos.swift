import SwiftUI

// ============================================================================
// REGALOS TÍPICOS DEL DESTINO (pestaña Lista › Regalos): «💡 Típico de Lisboa:
// azulejos, conservas…». Salen de tres sitios, sin repetir:
//  · La guía de Wikivoyage de la ciudad (negritas de la sección Comprar).
//  · Una lista propia por zonas de España (Toledo, Galicia, Asturias…).
//  · Una lista propia por países.
// Tocando uno, se lo dais a alguien que aún no tiene regalo decidido o se
// apunta como regalo nuevo.
// ============================================================================

enum RegalosTipicos {
    /// Como mucho 10 ideas: primero las de la ciudad (Wikivoyage), luego la zona o el país.
    static func sugerencias(_ e: Escapada, guia: GuiaDestino?) -> [String] {
        var lista: [String] = []
        func anadir(_ cosas: [String]) {
            for c in cosas {
                let clave = HorarioOSM.normalizar(c)
                guard !clave.isEmpty, !lista.contains(where: { HorarioOSM.normalizar($0) == clave }) else { continue }
                lista.append(c)
            }
        }
        anadir(guia?.comprar ?? [])
        let destino = " " + HorarioOSM.normalizar(e.destino + " " + e.titulo) + " "
        let pais = e.paisCodigo.uppercased()
        if pais == "ES" || pais.isEmpty {
            if let zona = zonasEspana.first(where: { z in z.claves.contains { destino.contains(" \($0) ") } }) {
                anadir(zona.cosas)
            } else if pais == "ES" {
                anadir(espanaGeneral)
            }
        }
        if pais != "ES", let delPais = porPais[pais] {
            anadir(delPais)
        }
        return Array(lista.prefix(10))
    }

    /// "Lisboa" de "Lisboa, Portugal".
    static func lugar(_ e: Escapada) -> String {
        let primero = e.destino.split(separator: ",").first.map { String($0).recortado } ?? ""
        return primero.isEmpty ? e.titulo : primero
    }

    // MARK: Zonas de España

    private struct Zona {
        let claves: [String]                // palabras del destino (sin tildes ni mayúsculas)
        let cosas: [String]
    }

    private static let espanaGeneral = [
        "Turrón", "Jamón o embutido de la zona", "Queso de la zona", "Aceite de oliva", "Vino de la zona", "Dulces típicos"
    ]

    private static let zonasEspana: [Zona] = [
        Zona(claves: ["toledo"], cosas: ["Mazapán de Toledo", "Damasquinado", "Espada toledana", "Cerámica de Talavera"]),
        Zona(claves: ["segovia", "la granja"], cosas: ["Ponche segoviano", "Judiones de La Granja", "Cristal de La Granja"]),
        Zona(claves: ["avila"], cosas: ["Yemas de Santa Teresa", "Judías de El Barco"]),
        Zona(claves: ["salamanca"], cosas: ["Jamón de Guijuelo", "Farinato", "Lentejas de La Armuña", "Joyería charra"]),
        Zona(claves: ["leon", "astorga", "ponferrada", "bierzo"], cosas: ["Cecina de León", "Mantecadas de Astorga", "Botillo del Bierzo"]),
        Zona(claves: ["burgos"], cosas: ["Morcilla de Burgos", "Queso de Burgos", "Vino de Ribera del Duero"]),
        Zona(claves: ["valladolid", "penafiel"], cosas: ["Vino de Ribera del Duero o Rueda", "Queso de oveja"]),
        Zona(claves: ["soria"], cosas: ["Mantequilla de Soria", "Torreznos de Soria"]),
        Zona(claves: ["cuenca"], cosas: ["Alajú", "Resolí", "Cerámica conquense"]),
        Zona(claves: ["guadalajara", "siguenza", "alcarria"], cosas: ["Miel de la Alcarria", "Bizcochos borrachos"]),
        Zona(claves: ["albacete"], cosas: ["Navaja de Albacete", "Queso manchego"]),
        Zona(claves: ["ciudad real", "almagro", "la mancha", "consuegra"], cosas: ["Queso manchego", "Berenjenas de Almagro", "Encaje de bolillos"]),
        Zona(claves: ["madrid"], cosas: ["Caramelos de violeta", "Rosquillas de San Isidro", "Abanico", "Barquillos"]),
        Zona(claves: ["barcelona"], cosas: ["Cava", "Fuet", "Baldosa de Gaudí (panot)"]),
        Zona(claves: ["girona", "costa brava", "figueres", "cadaques"], cosas: ["Ratafía", "Xuixo de Girona"]),
        Zona(claves: ["tarragona", "reus", "salou", "priorat"], cosas: ["Vino del Priorat", "Avellanas de Reus", "Vermut de Reus"]),
        Zona(claves: ["valencia"], cosas: ["Horchata embotellada", "Fartons", "Arroz de Valencia", "Cerámica de Manises", "Abanico"]),
        Zona(claves: ["alicante", "benidorm", "jijona", "xixona"], cosas: ["Turrón de Jijona y de Alicante", "Peladillas"]),
        Zona(claves: ["murcia", "cartagena"], cosas: ["Pimentón de Murcia", "Vino de Jumilla", "Conservas de Murcia"]),
        Zona(claves: ["sevilla"], cosas: ["Abanico", "Mantón de Manila", "Tortas de aceite", "Azulejo de Triana", "Aceite de oliva"]),
        Zona(claves: ["cordoba"], cosas: ["Vino de Montilla-Moriles", "Cuero cordobés", "Filigrana de plata", "Pastel cordobés"]),
        Zona(claves: ["granada", "alhambra", "alpujarra"], cosas: ["Cerámica de Fajalauza", "Taracea", "Piononos de Santa Fe", "Farol granadino"]),
        Zona(claves: ["malaga", "marbella", "nerja", "ronda"], cosas: ["Vino dulce de Málaga", "Pasas de Málaga", "Aceite de oliva"]),
        Zona(claves: ["cadiz", "jerez", "sanlucar", "tarifa", "vejer", "conil"], cosas: ["Vino de Jerez", "Manzanilla de Sanlúcar", "Atún de almadraba en conserva", "Tocino de cielo"]),
        Zona(claves: ["huelva", "aracena", "jabugo", "isla cristina"], cosas: ["Jamón ibérico de Jabugo", "Mojama", "Vino del Condado"]),
        Zona(claves: ["jaen", "ubeda", "baeza", "cazorla"], cosas: ["Aceite de oliva virgen extra", "Cerámica de Úbeda"]),
        Zona(claves: ["caceres", "trujillo", "merida", "badajoz", "extremadura", "plasencia", "la vera"], cosas: ["Torta del Casar", "Pimentón de la Vera", "Jamón ibérico de Extremadura"]),
        Zona(claves: ["santiago", "compostela", "galicia", "coruna", "vigo", "lugo", "pontevedra", "ourense", "sanxenxo", "rias baixas", "cambados"],
             cosas: ["Tarta de Santiago", "Queso tetilla", "Licor café", "Azabache", "Albariño", "Conservas de marisco"]),
        Zona(claves: ["asturias", "oviedo", "gijon", "llanes", "cangas de onis", "covadonga", "cudillero"], cosas: ["Sidra", "Queso de Cabrales", "Fabada en lata", "Carbayones"]),
        Zona(claves: ["cantabria", "santander", "santillana", "comillas", "laredo", "potes", "santona", "san vicente de la barquera"],
             cosas: ["Sobaos pasiegos", "Quesadas", "Anchoas de Santoña", "Orujo de Liébana"]),
        Zona(claves: ["san sebastian", "donostia", "bilbao", "vitoria", "pais vasco", "euskadi", "getaria", "hondarribia", "zarautz"],
             cosas: ["Txakoli", "Queso Idiazabal", "Pastel vasco", "Anchoas del Cantábrico", "Boina vasca"]),
        Zona(claves: ["pamplona", "navarra", "olite", "tudela"], cosas: ["Pimientos del piquillo", "Pacharán", "Queso Roncal", "Espárragos de Navarra"]),
        Zona(claves: ["logrono", "rioja", "haro"], cosas: ["Vino de Rioja", "Fardelejos", "Pimientos asados"]),
        Zona(claves: ["zaragoza", "huesca", "teruel", "aragon", "jaca", "albarracin"], cosas: ["Frutas de Aragón", "Adoquines del Pilar", "Jamón de Teruel", "Melocotón de Calanda"]),
        // Las islas, de la más concreta a la más general: «La Palma» antes que «Palma» (Mallorca),
        // y Menorca e Ibiza antes que «Baleares».
        Zona(claves: ["tenerife", "gran canaria", "lanzarote", "fuerteventura", "la palma", "canarias", "las palmas", "la gomera"],
             cosas: ["Mojo picón", "Ron miel", "Queso canario", "Productos de aloe vera", "Vino de Lanzarote"]),
        Zona(claves: ["menorca", "mahon", "ciutadella"], cosas: ["Queso de Mahón", "Avarcas", "Gin de Menorca"]),
        Zona(claves: ["ibiza", "eivissa", "formentera"], cosas: ["Hierbas ibicencas", "Sal de Ibiza"]),
        Zona(claves: ["mallorca", "palma", "soller", "baleares"], cosas: ["Ensaimada", "Sobrasada", "Perlas de Mallorca", "Siurell"])
    ]

    // MARK: Países

    private static let porPais: [String: [String]] = [
        "PT": ["Azulejo", "Conservas de sardinas", "Vino de Oporto", "Gallo de Barcelos", "Artículos de corcho", "Ginjinha"],
        "FR": ["Macarons", "Quesos franceses", "Vino o champán", "Mostaza de Dijon", "Jabón de Marsella", "Galletas de mantequilla"],
        "IT": ["Limoncello", "Pasta artesanal", "Aceite de oliva", "Cafetera moka y café", "Cerámica pintada", "Parmesano"],
        "GB": ["Té inglés", "Shortbread", "Mermelada", "Taza o tetera", "Whisky escocés"],
        "IE": ["Whiskey irlandés", "Jersey de lana Aran", "Licor de crema irlandesa", "Té irlandés"],
        "DE": ["Jarra de cerveza", "Lebkuchen", "Gominolas Haribo", "Mostaza alemana", "Vino Riesling"],
        "AT": ["Bombones Mozartkugeln", "Tarta Sacher en caja", "Barquillos Manner", "Vino Grüner Veltliner"],
        "CH": ["Chocolate suizo", "Navaja suiza", "Queso Gruyère", "Cencerro"],
        "BE": ["Bombones belgas", "Galletas speculoos", "Cerveza belga", "Encaje de Brujas"],
        "NL": ["Stroopwafels", "Queso Gouda o Edam", "Bulbos de tulipán", "Cerámica azul de Delft", "Zuecos en miniatura"],
        "LU": ["Vino del Mosela", "Cerámica de Villeroy & Boch"],
        "DK": ["Galletas danesas de mantequilla", "Regaliz", "Piezas de LEGO"],
        "SE": ["Caballito de Dala", "Caramelos y regaliz", "Pan crujiente (knäckebröd)"],
        "NO": ["Jersey noruego", "Queso marrón (brunost)", "Figura de trol", "Salmón ahumado"],
        "FI": ["Chocolate Fazer", "Regaliz salado (salmiakki)", "Taza de los Mumin", "Diseño Marimekko"],
        "IS": ["Jersey de lana (lopapeysa)", "Sal islandesa", "Chocolate islandés"],
        "EE": ["Mazapán de Tallin", "Licor Vana Tallinn"],
        "LV": ["Bálsamo negro de Riga", "Ámbar"],
        "LT": ["Ámbar", "Lino lituano"],
        "CZ": ["Cristal de Bohemia", "Marionetas", "Granates", "Becherovka", "Obleas de Karlovy Vary"],
        "PL": ["Cerámica de Bolesławiec", "Ámbar", "Vodka polaco", "Galletas de jengibre de Toruń"],
        "HU": ["Pimentón húngaro", "Vino Tokaji", "Pálinka", "Salami húngaro", "Bordados"],
        "SI": ["Miel eslovena", "Sal de Piran", "Encaje de Idrija"],
        "HR": ["Corbata croata", "Aceite de oliva", "Lavanda de Hvar", "Licor marrasquino", "Corazón de Licitar"],
        "BG": ["Productos de rosa de Bulgaria", "Rakia"],
        "GR": ["Aceite de oliva", "Miel griega", "Ouzo", "Ojo griego (mati)", "Pistachos de Egina", "Jabón de aceite de oliva"],
        "MT": ["Encaje maltés", "Cristal de Malta", "Licor de chumbera (bajtra)"],
        "TR": ["Delicias turcas (lokum)", "Té y vasos turcos", "Especias", "Ojo turco (nazar)", "Café turco"],
        "MA": ["Aceite de argán", "Babuchas", "Lámpara de metal", "Especias", "Tetera y té", "Cerámica"],
        "EG": ["Papiro", "Esencias y perfumes", "Algodón egipcio", "Figuras de alabastro", "Especias"],
        "JO": ["Productos del mar Muerto", "Arena de colores de Petra"],
        "AE": ["Dátiles", "Perfume de oud", "Café árabe"],
        "US": ["Dulces y snacks americanos", "Camiseta de una universidad", "Salsa barbacoa", "Taza de la ciudad"],
        "CA": ["Sirope de arce", "Galletas de arce", "Vino de hielo", "Salmón ahumado"],
        "MX": ["Tequila o mezcal", "Alebrijes", "Artesanía de barro", "Vainilla", "Chocolate de Oaxaca"],
        "CU": ["Ron cubano", "Puros", "Café cubano"],
        "DO": ["Larimar", "Ron dominicano", "Mamajuana", "Café", "Puros"],
        "CO": ["Café colombiano", "Mochila wayúu", "Aguardiente", "Sombrero vueltiao"],
        "PE": ["Pisco", "Prendas de alpaca", "Chocolate peruano", "Café peruano"],
        "AR": ["Mate y bombilla", "Dulce de leche", "Alfajores", "Vino Malbec", "Artículos de cuero"],
        "BR": ["Café brasileño", "Cachaça", "Chanclas Havaianas", "Cintas del Señor de Bonfim"],
        "JP": ["Té matcha", "KitKat de sabores", "Palillos", "Sake", "Papelería japonesa"],
        "KR": ["Cosmética coreana", "Té de ginseng", "Palillos de metal"],
        "CN": ["Té chino", "Seda", "Abanico", "Palillos"],
        "TH": ["Seda tailandesa", "Pantalones de elefantes", "Pasta de curry", "Bálsamo de tigre"],
        "VN": ["Café vietnamita y filtro phin", "Sombrero cónico (nón lá)", "Laca vietnamita"],
        "ID": ["Batik", "Café de Indonesia", "Artesanía de madera"],
        "IN": ["Especias", "Té de la India", "Pashmina", "Incienso"],
        "AU": ["Galletas Tim Tam", "Vegemite", "Bumerán"],
        "NZ": ["Miel de manuka", "Lana merino"]
    ]
}

// ============================================================================
// FILA EN LA SECCIÓN DE REGALOS
// ============================================================================

struct FilaRegalosTipicos: View {
    @Environment(Almacen.self) var almacen
    @ObservedObject private var guias = ServicioGuias.compartido
    let escapada: Escapada
    @Binding var hoja: HojaDetalle?

    var body: some View {
        let lista = RegalosTipicos.sugerencias(escapada, guia: guias.guia(escapada.destino))
        // Personas apuntadas a las que aún no se ha decidido qué traer.
        let sinDecidir = almacen.regalosDe(escapada.id).filter { !$0.comprado && $0.que.recortado.isEmpty }
        if !lista.isEmpty && !escapada.yaVivida {
            VStack(alignment: .leading, spacing: 6) {
                Text("💡 Típico de \(RegalosTipicos.lugar(escapada))")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(lista, id: \.self) { cosa in
                            Menu {
                                if !sinDecidir.isEmpty {
                                    Section("Para…") {
                                        ForEach(sinDecidir) { r in
                                            Button(r.paraQuien) {
                                                almacen.actualizar(r.id, en: .regalos, campos: ["que": cosa])
                                            }
                                        }
                                    }
                                }
                                Button {
                                    hoja = .regaloNuevo(cosa)
                                } label: {
                                    Label("Regalo nuevo…", systemImage: "plus")
                                }
                            } label: {
                                Text(cosa)
                                    .font(.caption)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color.accentColor.opacity(0.12))
                                    .foregroundStyle(Color.accentColor)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }
                Text(sinDecidir.isEmpty
                     ? "Toca uno para apuntarlo como regalo."
                     : "Toca uno para dárselo a quien aún no tiene regalo decidido.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
        }
    }
}
