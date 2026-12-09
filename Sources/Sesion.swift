import Foundation
import SwiftUI

/// Con quién se comparte un espacio. Se guarda en el documento del espacio (`tipo`);
/// los espacios de antes, sin ese campo, son de pareja.
enum TipoEspacio: String, Codable, CaseIterable, Identifiable {
    case pareja
    case grupo
    /// Viajes de trabajo: gestores y viajeros, visados y un aspecto más profesional (Empresa.swift).
    case empresa

    var id: String { rawValue }

    var etiqueta: String {
        switch self {
        case .pareja: return "En pareja"
        case .grupo: return "Grupo de amigos"
        case .empresa: return "Empresa"
        }
    }

    var tituloPorDefecto: String {
        switch self {
        case .pareja: return "Nuestras escapadas"
        case .grupo: return "Escapadas con amigos"
        case .empresa: return "Viajes de empresa"
        }
    }

    var emojiPorDefecto: String {
        switch self {
        case .pareja: return "💑"
        case .grupo: return "🍻"
        case .empresa: return "💼"
        }
    }
}

/// Un espacio en el que está este iPhone. Se guarda solo en el iPhone (UserDefaults);
/// el título, el emoji y el tipo de verdad están en la nube y se copian aquí para el selector.
struct EspacioGuardado: Codable, Identifiable, Equatable {
    var codigo: String
    /// Quién soy en ESTE espacio (puede ser otro ID si recuperaste tu nombre al unirte).
    var miId: String
    var miNombre: String
    var titulo: String = ""
    var emoji: String = ""
    var tipo: TipoEspacio = .pareja
    /// Creado en este iPhone: el título, el emoji y el tipo aún no se han subido a la nube.
    var datosPorSubir: Bool = false

    var id: String { codigo }
    var tituloVisible: String { titulo.recortado.isEmpty ? tipo.tituloPorDefecto : titulo.recortado }
    var emojiVisible: String { emoji.recortado.isEmpty ? tipo.emojiPorDefecto : emoji.recortado }

    enum CodingKeys: String, CodingKey {
        case codigo, miId, miNombre, titulo, emoji, tipo, datosPorSubir
    }

    init(codigo: String, miId: String, miNombre: String, titulo: String = "", emoji: String = "",
         tipo: TipoEspacio = .pareja, datosPorSubir: Bool = false) {
        self.codigo = codigo
        self.miId = miId
        self.miNombre = miNombre
        self.titulo = titulo
        self.emoji = emoji
        self.tipo = tipo
        self.datosPorSubir = datosPorSubir
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        codigo = c.valor(.codigo, "")
        miId = c.valor(.miId, "")
        miNombre = c.valor(.miNombre, "")
        titulo = c.valor(.titulo, "")
        emoji = c.valor(.emoji, "")
        tipo = c.valor(.tipo, TipoEspacio.pareja)
        datosPorSubir = c.valor(.datosPorSubir, false)
    }
}

/// Identidad de ESTE iPhone y los espacios en los que está (la pareja, los amigos…).
/// `codigo`, `miId` y `miNombre` son siempre los del espacio abierto ahora.
@MainActor
final class Sesion: ObservableObject {
    private enum Clave {
        static let id = "escapadas_mi_id_v2"
        static let nombre = "escapadas_mi_nombre_v2"
        static let codigo = "escapadas_codigo_v2"
        static let espacios = "escapadas_espacios_v1"
    }

    @Published private(set) var miId: String
    @Published private(set) var miNombre: String
    @Published private(set) var codigo: String
    /// Todos los espacios de este iPhone, en el orden en que se añadieron.
    @Published private(set) var espacios: [EspacioGuardado]
    /// El ID con el que este iPhone entra en un espacio nuevo.
    private(set) var idBase: String

    var estaConfigurada: Bool {
        !miNombre.recortado.isEmpty && Sesion.codigoValido(codigo)
    }

    var espacioActual: EspacioGuardado? {
        espacios.first(where: { $0.codigo == codigo })
    }

    init() {
        let d = UserDefaults.standard
        let base: String
        if let guardado = d.string(forKey: Clave.id), !guardado.isEmpty {
            base = guardado
        } else {
            base = nuevoId()
            d.set(base, forKey: Clave.id)
        }
        idBase = base
        let nombre = d.string(forKey: Clave.nombre) ?? ""
        let actual = d.string(forKey: Clave.codigo) ?? ""

        var lista: [EspacioGuardado] = []
        if let datos = d.data(forKey: Clave.espacios),
           let leida = try? JSONDecoder().decode([EspacioGuardado].self, from: datos) {
            lista = leida.filter { Sesion.codigoValido($0.codigo) }
        }
        // Versiones de antes: un solo espacio, el de la pareja. Pasa a ser el primero de la lista.
        if lista.isEmpty && Sesion.codigoValido(actual) {
            lista = [EspacioGuardado(codigo: actual, miId: base, miNombre: nombre)]
        }
        espacios = lista

        if let e = lista.first(where: { $0.codigo == actual }) {
            codigo = e.codigo
            miId = e.miId.isEmpty ? base : e.miId
            miNombre = e.miNombre.isEmpty ? nombre : e.miNombre
        } else {
            codigo = ""
            miId = base
            miNombre = nombre
        }
        guardarLista()
    }

    /// Entra en un espacio (nuevo o ya guardado) y lo deja abierto. Si `id` viene informado,
    /// en ese espacio eres esa persona (sirve para recuperar tu nombre si reinstalas la app).
    /// `nuevo`: lo acabas de crear tú, con ese tipo, título y emoji (se suben a la nube al conectar).
    func entrar(nombre: String, codigo: String, id: String? = nil,
                nuevo: Bool = false, tipo: TipoEspacio = .pareja, titulo: String = "", emoji: String = "") {
        let d = UserDefaults.standard
        let limpio = nombre.recortado
        let normalizado = Sesion.normalizar(codigo)
        let idElegido = (id?.isEmpty == false) ? id! : nil

        if let i = espacios.firstIndex(where: { $0.codigo == normalizado }) {
            espacios[i].miNombre = limpio
            if let idElegido = idElegido { espacios[i].miId = idElegido }
        } else {
            var e = EspacioGuardado(codigo: normalizado, miId: idElegido ?? idBase, miNombre: limpio)
            if nuevo {
                e.tipo = tipo
                e.titulo = titulo.recortado
                e.emoji = emoji.recortado
                e.datosPorSubir = true
            }
            espacios.append(e)
        }
        // Con un solo espacio, recuperar tu ID es recuperar el de este iPhone (como antes).
        if let idElegido = idElegido, espacios.count == 1 {
            idBase = idElegido
            d.set(idElegido, forKey: Clave.id)
        }
        d.set(limpio, forKey: Clave.nombre)
        guardarLista()
        cambiar(a: normalizado)
    }

    /// Abre otro de los espacios guardados.
    func cambiar(a codigoDestino: String) {
        guard let e = espacios.first(where: { $0.codigo == codigoDestino }) else { return }
        miId = e.miId.isEmpty ? idBase : e.miId
        miNombre = e.miNombre
        codigo = e.codigo
        UserDefaults.standard.set(e.codigo, forKey: Clave.codigo)
    }

    func cambiarNombre(_ nuevo: String) {
        let limpio = nuevo.recortado
        guard !limpio.isEmpty else { return }
        miNombre = limpio
        UserDefaults.standard.set(limpio, forKey: Clave.nombre)
        if let i = espacios.firstIndex(where: { $0.codigo == codigo }) {
            espacios[i].miNombre = limpio
            guardarLista()
        }
    }

    /// Lo que dice la nube del espacio abierto (título, emoji y tipo), para el selector.
    /// Mientras lo creado en este iPhone no se ha subido, manda lo de aquí.
    func actualizarDatos(codigo c: String, titulo: String, emoji: String, tipo: TipoEspacio) {
        guard let i = espacios.firstIndex(where: { $0.codigo == c }), !espacios[i].datosPorSubir else { return }
        guard espacios[i].titulo != titulo || espacios[i].emoji != emoji || espacios[i].tipo != tipo else { return }
        espacios[i].titulo = titulo
        espacios[i].emoji = emoji
        espacios[i].tipo = tipo
        guardarLista()
    }

    /// Ya están en la nube el título, el emoji y el tipo de un espacio creado aquí.
    func marcarDatosSubidos(codigo c: String) {
        guard let i = espacios.firstIndex(where: { $0.codigo == c }), espacios[i].datosPorSubir else { return }
        espacios[i].datosPorSubir = false
        guardarLista()
    }

    /// Sale del espacio abierto (en este iPhone; los datos siguen en la nube) y abre el
    /// siguiente que haya. Sin ninguno, vuelve a la bienvenida. Mantiene el ID y el nombre.
    func salir() {
        espacios.removeAll { $0.codigo == codigo }
        guardarLista()
        if let siguiente = espacios.first {
            cambiar(a: siguiente.codigo)
        } else {
            codigo = ""
            miId = idBase
            UserDefaults.standard.removeObject(forKey: Clave.codigo)
        }
    }

    // MARK: Espacios que llegan de tus otros dispositivos (SincroEspacios.swift)

    /// Añade un espacio que has añadido en otro dispositivo, como la misma persona (su miId).
    /// No cambia el espacio abierto (salvo que no hubiera ninguno).
    func anadirDeOtroDispositivo(_ e: EspacioGuardado) {
        guard Sesion.codigoValido(e.codigo), !espacios.contains(where: { $0.codigo == e.codigo }) else { return }
        var nuevo = e
        nuevo.datosPorSubir = false
        if nuevo.miId.isEmpty { nuevo.miId = idBase }
        if nuevo.miNombre.recortado.isEmpty { nuevo.miNombre = miNombre }
        espacios.append(nuevo)
        guardarLista()
        if codigo.isEmpty { cambiar(a: nuevo.codigo) }
    }

    /// Quita un espacio del que has salido en otro dispositivo (si es el abierto, como «Salir»).
    func quitarDeOtroDispositivo(_ c: String) {
        guard espacios.contains(where: { $0.codigo == c }) else { return }
        if c == codigo {
            salir()
        } else {
            espacios.removeAll { $0.codigo == c }
            guardarLista()
        }
    }

    private func guardarLista() {
        if let datos = try? JSONEncoder().encode(espacios) {
            UserDefaults.standard.set(datos, forKey: Clave.espacios)
        }
    }

    // MARK: Códigos de espacio

    nonisolated static func normalizar(_ texto: String) -> String {
        let permitidos = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
        let mayusculas = texto.recortado.uppercased().replacingOccurrences(of: " ", with: "-")
        return String(mayusculas.filter { permitidos.contains($0) })
    }

    nonisolated static func codigoValido(_ codigo: String) -> Bool {
        codigo.count >= 12
    }

    /// Código largo y aleatorio, por ejemplo "K7QM-X2PD-9TRW" (sin letras que se confunden).
    nonisolated static func generarCodigo() -> String {
        let alfabeto = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var grupos: [String] = []
        for _ in 0..<3 {
            var grupo = ""
            for _ in 0..<4 {
                grupo.append(alfabeto.randomElement() ?? "X")
            }
            grupos.append(grupo)
        }
        return grupos.joined(separator: "-")
    }
}
