import SwiftUI
import PhotosUI
import UIKit

// ============================================================================
// COCHE DE ALQUILER (pestaña Reservas)
//  · Recogida y devolución, con hora y sitio: salen en la línea del tiempo del
//    Plan, en los avisos del iPhone y en el Calendario.
//  · Combustible: con lleno/lleno, el aviso de la devolución recuerda repostar.
//  · Fotos del coche al recogerlo y al devolverlo (con la fecha), por si luego
//    os cobran un golpe que ya tenía. Se guardan como los billetes.
//  · El precio va a Gastos como el de las demás reservas (PrecioReserva.swift).
//  · Una opción «Coche de alquiler» de la pestaña Opciones ya pasa a Reservas.
//  · La revisión del viaje mira que la recogida y la devolución cuadren con
//    los vuelos y trenes, y recuerda hacer las fotos.
// ============================================================================

enum PoliticaCombustible: String, CaseIterable, Identifiable {
    case lleno, mismoNivel, prepago, otra

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .lleno: return "Lleno / lleno"
        case .mismoNivel: return "Mismo nivel"
        case .prepago: return "Depósito prepagado"
        case .otra: return "Otra o no lo sé"
        }
    }

    var consejo: String {
        switch self {
        case .lleno: return "Se recoge lleno y hay que devolverlo lleno: si no, os cobran el combustible, normalmente bastante más caro."
        case .mismoNivel: return "Hay que devolverlo con el mismo nivel: haced una foto al indicador al recogerlo."
        case .prepago: return "El depósito ya está pagado: no hace falta repostar al final (lo que sobre no se devuelve)."
        case .otra: return ""
        }
    }
}

struct CocheAlquiler: Identifiable, Codable {
    var id: String = nuevoId()
    var escapadaId: String = ""
    var empresa: String = ""                // Hertz, Europcar, Goldcar…
    var modelo: String = ""                 // "Fiat 500 o similar"
    var matricula: String = ""              // se apunta al recogerlo (hoteles en zonas ZTL, aparcamientos…)
    var recogida: Date = Date()
    var lugarRecogida: String = ""          // oficina, aeropuerto o estación
    var latRecogida: Double? = nil
    var lonRecogida: Double? = nil
    var devolucion: Date = Date()
    var mismoSitio: Bool = true             // se devuelve donde se recoge
    var lugarDevolucion: String = ""
    var latDevolucion: Double? = nil
    var lonDevolucion: Double? = nil
    var combustible: String = PoliticaCombustible.lleno.rawValue
    var seguro: String = ""                 // "Todo riesgo sin franquicia", "Franquicia 1.200 €"…
    var localizador: String = ""
    var urlReserva: String = ""
    var notas: String = ""
    var creadoPorId: String = ""
    var creadoEn: Date = Date()

    enum CodingKeys: String, CodingKey {
        case id, escapadaId, empresa, modelo, matricula
        case recogida, lugarRecogida, latRecogida, lonRecogida
        case devolucion, mismoSitio, lugarDevolucion, latDevolucion, lonDevolucion
        case combustible, seguro, localizador, urlReserva, notas, creadoPorId, creadoEn
    }
}

extension CocheAlquiler {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.valor(.id, nuevoId())
        escapadaId = c.valor(.escapadaId, "")
        empresa = c.valor(.empresa, "")
        modelo = c.valor(.modelo, "")
        matricula = c.valor(.matricula, "")
        recogida = c.valor(.recogida, Date())
        lugarRecogida = c.valor(.lugarRecogida, "")
        latRecogida = try? c.decodeIfPresent(Double.self, forKey: .latRecogida)
        lonRecogida = try? c.decodeIfPresent(Double.self, forKey: .lonRecogida)
        devolucion = c.valor(.devolucion, Date())
        mismoSitio = c.valor(.mismoSitio, true)
        lugarDevolucion = c.valor(.lugarDevolucion, "")
        latDevolucion = try? c.decodeIfPresent(Double.self, forKey: .latDevolucion)
        lonDevolucion = try? c.decodeIfPresent(Double.self, forKey: .lonDevolucion)
        combustible = c.valor(.combustible, PoliticaCombustible.lleno.rawValue)
        seguro = c.valor(.seguro, "")
        localizador = c.valor(.localizador, "")
        urlReserva = c.valor(.urlReserva, "")
        notas = c.valor(.notas, "")
        creadoPorId = c.valor(.creadoPorId, "")
        creadoEn = c.valor(.creadoEn, Date())
    }
}

extension CocheAlquiler {
    /// La empresa o, si no la tiene, "Coche de alquiler".
    var nombreVisible: String { empresa.recortado.isEmpty ? "Coche de alquiler" : empresa }

    var politica: PoliticaCombustible { PoliticaCombustible(rawValue: combustible) ?? .otra }

    /// Dónde se devuelve (el mismo sitio de la recogida si `mismoSitio`).
    var sitioDevolucion: String { mismoSitio ? lugarRecogida : lugarDevolucion }
    var latDevolucionReal: Double? { mismoSitio ? latRecogida : latDevolucion }
    var lonDevolucionReal: Double? { mismoSitio ? lonRecogida : lonDevolucion }

    /// Para «Cómo llegar» a la oficina de recogida.
    func lugarRecogidaMapa(destino: String) -> LugarMapa? {
        CocheAlquiler.lugar(lugarRecogida, latRecogida, lonRecogida, destino: destino)
    }

    /// Para «Cómo llegar» a la oficina de devolución.
    func lugarDevolucionMapa(destino: String) -> LugarMapa? {
        CocheAlquiler.lugar(sitioDevolucion, latDevolucionReal, lonDevolucionReal, destino: destino)
    }

    private static func lugar(_ texto: String, _ lat: Double?, _ lon: Double?, destino: String) -> LugarMapa? {
        let t = texto.recortado
        if let lat = lat, let lon = lon {
            return LugarMapa(nombre: t.isEmpty ? destino : t, latitud: lat, longitud: lon)
        }
        guard !t.isEmpty else { return nil }
        return LugarMapa(nombre: destino.isEmpty ? t : "\(t), \(destino)")
    }

    /// Horas propuestas para un coche nuevo: recogerlo 1 h después de que llegue el vuelo o tren
    /// de ida y devolverlo 2 h 30 min antes del vuelo de vuelta (1 h antes del tren).
    /// Sin billetes, el primer día a las 10:00 y el último a las 18:00.
    @MainActor
    static func horasSugeridas(_ e: Escapada, almacen: Almacen) -> (recogida: Date, devolucion: Date) {
        var recogida = e.fechaInicio.conHora(10)
        var devolucion = e.fechaFin.conHora(18)
        let limiteIda = e.fechaInicio.inicioDelDia.sumando(dias: 2)
        // Las horas de los vuelos, "de reloj" (como en el billete), igual que las del coche.
        var llegadas: [Date] = []
        var salidasVuelo: [Date] = []
        var salidasTren: [Date] = []
        for v in almacen.vuelosDe(e.id) {
            if v.trayecto == "Vuelta" {
                salidasVuelo.append(v.fechaHoraSalida.mismaHoraDeReloj(de: v.zonaDeSalida, a: .current))
            } else {
                llegadas.append(v.fechaHoraLlegada.mismaHoraDeReloj(de: v.zonaDeLlegada, a: .current))
            }
        }
        // Los trenes, con la hora de allí (viaje con zona; si no, igual que siempre).
        for t in almacen.trenesDe(e.id) {
            if t.trayecto == "Vuelta" {
                salidasTren.append(e.horaParaSelector(t.fechaHoraSalida))
            } else {
                llegadas.append(e.horaParaSelector(t.fechaHoraLlegada))
            }
        }
        if let llegada = llegadas.filter({ $0 < limiteIda }).max() {
            recogida = llegada.addingTimeInterval(3600)
        }
        if let s = salidasVuelo.min() {
            devolucion = s.addingTimeInterval(-150 * 60)
        } else if let s = salidasTren.min() {
            devolucion = s.addingTimeInterval(-60 * 60)
        }
        if devolucion <= recogida { devolucion = recogida.addingTimeInterval(24 * 3600) }
        return (redondear(recogida), redondear(devolucion))
    }

    /// A la media hora más cercana (10:47 → 11:00).
    private static func redondear(_ f: Date) -> Date {
        let t = f.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (t / 1800).rounded() * 1800)
    }
}

extension Almacen {
    func cochesDe(_ id: String) -> [CocheAlquiler] {
        agrupado(.coches, coches, por: { $0.escapadaId }, orden: { $0.recogida < $1.recogida })[id] ?? []
    }

    /// Recogida y devolución de los coches de un día (para la línea del tiempo, VistaHoy.swift).
    func eventosCoche(de escapada: Escapada, fecha: Date) -> [EventoLinea] {
        let cal = Calendar.current
        var lista: [EventoLinea] = []
        for c in cochesDe(escapada.id) {
            // Viaje con zona: el día y la hora, los de allí (ZonaHoraria.swift).
            if cal.isDate(escapada.horaParaSelector(c.recogida), inSameDayAs: fecha) {
                let lugar = c.lugarRecogidaMapa(destino: escapada.destino)
                lista.append(EventoLinea(
                    id: "cocheR-\(c.id)",
                    hora: c.recogida,
                    titulo: "Recoger el coche: \(c.nombreVisible)",
                    subtitulo: [c.lugarRecogida, c.modelo].filter { !$0.isEmpty }.joined(separator: " · "),
                    icono: "🚗",
                    actividadId: nil,
                    completada: false,
                    enlace: urlDesdeTexto(c.urlReserva),
                    ruta: lugar?.urlPreferida,
                    lugar: lugar,
                    zona: escapada.zonaSiTiene
                ))
            }
            if cal.isDate(escapada.horaParaSelector(c.devolucion), inSameDayAs: fecha) {
                let lugar = c.lugarDevolucionMapa(destino: escapada.destino)
                var detalles = [c.sitioDevolucion]
                if c.politica == .lleno { detalles.append("⛽ con el depósito lleno") }
                lista.append(EventoLinea(
                    id: "cocheD-\(c.id)",
                    hora: c.devolucion,
                    titulo: "Devolver el coche: \(c.nombreVisible)",
                    subtitulo: detalles.filter { !$0.isEmpty }.joined(separator: " · "),
                    icono: "🔑",
                    actividadId: nil,
                    completada: false,
                    enlace: urlDesdeTexto(c.urlReserva),
                    ruta: lugar?.urlPreferida,
                    lugar: lugar,
                    zona: escapada.zonaSiTiene
                ))
            }
        }
        return lista
    }
}

// ============================================================================
// REVISIÓN DEL VIAJE (se suma a la de RevisionViaje.swift)
// ============================================================================

extension Almacen {
    /// Que la recogida y la devolución cuadren con el viaje y con los vuelos o trenes,
    /// y que no se olviden las fotos al recogerlo ni repostar al devolverlo.
    func revisarCoches(_ e: Escapada) -> ResultadoRevision {
        var r = ResultadoRevision()
        let coches = cochesDe(e.id)
        guard !coches.isEmpty else { return r }
        let cal = Calendar.current
        let ahora = Date()
        let inicio = e.fechaInicio.inicioDelDia
        let ultimoDia = e.fechaFin.inicioDelDia
        func dia(_ f: Date) -> String { f.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
        func hora(_ f: Date) -> String { f.formatted(date: .omitted, time: .shortened) }
        func punto(_ id: String, _ nivel: NivelRevision, _ icono: String, _ titulo: String, _ detalle: String,
                   _ accion: AccionRevision? = nil) {
            r.puntos.append(PuntoRevision(id: id, nivel: nivel, icono: icono, titulo: titulo, detalle: detalle, accion: accion))
        }

        // Horas "de reloj" (como en el billete), igual que las del coche.
        var llegadasIda: [(nombre: String, hora: Date)] = []
        var salidasVuelta: [(nombre: String, hora: Date, esVuelo: Bool)] = []
        for v in vuelosDe(e.id) {
            if v.trayecto == "Vuelta" {
                salidasVuelta.append((nombre: "vuelo", hora: v.fechaHoraSalida.mismaHoraDeReloj(de: v.zonaDeSalida, a: .current), esVuelo: true))
            } else {
                llegadasIda.append((nombre: "vuelo", hora: v.fechaHoraLlegada.mismaHoraDeReloj(de: v.zonaDeLlegada, a: .current)))
            }
        }
        for t in trenesDe(e.id) {
            if t.trayecto == "Vuelta" {
                salidasVuelta.append((nombre: "tren", hora: e.horaParaSelector(t.fechaHoraSalida), esVuelo: false))
            } else {
                llegadasIda.append((nombre: "tren", hora: e.horaParaSelector(t.fechaHoraLlegada)))
            }
        }

        for guardado in coches {
            // Las cuentas y los textos, con la hora de allí; lo de «ahora» y los formularios,
            // con el coche tal como está guardado.
            let c = e.enReloj(guardado)
            let revisar = AccionRevision(titulo: "Revisar", hoja: .coche(guardado))
            if c.devolucion <= c.recogida {
                punto("coche-horas-\(c.id)", .importante, "🚗", "Revisad las horas del coche",
                      "La devolución (\(dia(c.devolucion)), \(hora(c.devolucion))) es antes que la recogida (\(dia(c.recogida)), \(hora(c.recogida))).",
                      revisar)
                continue
            }
            let dR = c.recogida.inicioDelDia
            let dD = c.devolucion.inicioDelDia
            if dR < inicio.sumando(dias: -1) || dD > ultimoDia.sumando(dias: 1) {
                punto("coche-fuera-\(c.id)", .importante, "📅", "El coche no cuadra con las fechas del viaje",
                      "Es del \(dia(c.recogida)) al \(dia(c.devolucion)) y el viaje, del \(dia(inicio)) al \(dia(ultimoDia)).",
                      revisar)
            }

            // Recogerlo antes de llegar (el vuelo o tren de ida llega más tarde ese día).
            if let llegada = llegadasIda.filter({ cal.isDate($0.hora, inSameDayAs: c.recogida) }).max(by: { $0.hora < $1.hora }),
               llegada.hora > c.recogida {
                punto("coche-llegada-\(c.id)", .revisar, "🛬", "Recogéis el coche antes de llegar",
                      "La recogida es a las \(hora(c.recogida)) y el \(llegada.nombre) llega a las \(hora(llegada.hora)). Poned una hora posterior y, si os retrasáis, avisad a la oficina: algunas cierran o dan el coche a otro.",
                      revisar)
            }

            // Devolverlo con margen antes del vuelo o tren de vuelta.
            if let salida = salidasVuelta.filter({ cal.isDate($0.hora, inSameDayAs: c.devolucion) }).min(by: { $0.hora < $1.hora }) {
                let margen = Int(salida.hora.timeIntervalSince(c.devolucion) / 60)
                let minimo = salida.esVuelo ? 90 : 30
                if margen < 0 {
                    punto("coche-vuelta-\(c.id)", .importante, "⏰", "Devolvéis el coche después de que salga el \(salida.nombre)",
                          "La devolución es a las \(hora(c.devolucion)) y el \(salida.nombre) de vuelta sale a las \(hora(salida.hora)).",
                          revisar)
                } else if margen < minimo {
                    punto("coche-justo-\(c.id)", .revisar, "⏱️", "Devolución del coche muy justa",
                          "Solo \(margen) min entre dejar el coche y el \(salida.nombre). Contad con la cola de la devolución\(salida.esVuelo ? ", el traslado a la terminal y el control" : "").",
                          revisar)
                } else {
                    r.correctos.append("El coche se devuelve con tiempo antes de la vuelta")
                }
            }

            // El día de la recogida: fotos del coche.
            if ahora >= guardado.recogida.addingTimeInterval(-3 * 3600) && ahora <= guardado.recogida.addingTimeInterval(12 * 3600) {
                let fotos = billetesDe(reserva: c.id).filter { $0.titulo.hasPrefix(FotosCocheView.Momento.recogida.rawValue) }
                if fotos.isEmpty {
                    punto("coche-fotos-\(c.id)", .revisar, "📸", "Haced fotos del coche al recogerlo",
                          "Cada lado, los golpes y arañazos, el cuentakilómetros y el combustible. Quedan con la fecha por si luego os cobran algo que ya tenía.",
                          AccionRevision(titulo: "Hacer fotos", hoja: .fotosCoche(guardado)))
                }
            }

            // El día de la devolución con lleno/lleno: repostar cerca de la oficina.
            if c.politica == .lleno && cal.isDateInToday(guardado.devolucion) && ahora < guardado.devolucion {
                punto("coche-gasolina-\(c.id)", .info, "⛽", "Devolved el coche con el depósito lleno",
                      "Echad gasolina cerca de la oficina antes de las \(hora(c.devolucion)): si no, os cobran el combustible bastante más caro. Guardad el tique.")
            }
        }
        return r
    }
}

// ============================================================================
// SECCIÓN DE LA PESTAÑA RESERVAS
// ============================================================================

struct SeccionCochesAlquiler: View {
    @Environment(Almacen.self) var almacen
    let escapada: Escapada
    @Binding var hoja: HojaDetalle?

    var body: some View {
        Section {
            ForEach(almacen.cochesDe(escapada.id)) { coche in
                VStack(alignment: .leading, spacing: 8) {
                    TarjetaCoche(coche: escapada.enReloj(coche), destino: escapada.destino)   // con la hora de allí
                    BotonFotosCoche(coche: coche, hoja: $hoja)
                }
                .contentShape(Rectangle())
                .onTapGesture { hoja = .coche(coche) }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        almacen.borrarReserva(id: coche.id, de: .coches)
                    } label: {
                        Label("Borrar", systemImage: "trash")
                    }
                }
            }
            Button {
                hoja = .coche(nil)
            } label: {
                Label("Añadir coche de alquiler", systemImage: "car.fill")
            }
            // Sitios que merecen una parada en la carretera (ParadasCamino.swift).
            // (En una empresa no: no tiene sentido.)
            if almacen.capacidades.paradas && !almacen.cochesDe(escapada.id).isEmpty {
                Button {
                    hoja = .paradas
                } label: {
                    Label("Paradas por el camino", systemImage: "signpost.right")
                }
            }
        } header: {
            CabeceraSeccion(titulo: "Coche de alquiler")
        } footer: {
            Text("La recogida y la devolución salen en el Plan y en los avisos. Haced fotos del coche al recogerlo y al devolverlo: quedan guardadas con la fecha, por si os cobran un golpe que ya tenía.")
        }
    }
}

struct TarjetaCoche: View {
    let coche: CocheAlquiler
    let destino: String

    private var textoDevolucion: String {
        if coche.mismoSitio { return coche.lugarRecogida.isEmpty ? "" : " · mismo sitio" }
        return coche.lugarDevolucion.isEmpty ? "" : " · \(coche.lugarDevolucion)"
    }

    var body: some View {
        let recogida = coche.lugarRecogidaMapa(destino: destino)
        let enlace = urlDesdeTexto(coche.urlReserva)

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Chip(texto: "COCHE DE ALQUILER")
                Spacer()
                Text(coche.recogida.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption2)
                    .foregroundStyle(Tema.tintaSuave)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("🚗 \(coche.nombreVisible)")
                    .font(.titular(.headline))
                if !coche.modelo.isEmpty {
                    Text(coche.modelo)
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Label("Recogida: \(coche.recogida.formatted(date: .abbreviated, time: .shortened))\(coche.lugarRecogida.isEmpty ? "" : " · \(coche.lugarRecogida)")",
                      systemImage: "key.fill")
                    .font(.caption.weight(.semibold))
                Label("Devolución: \(coche.devolucion.formatted(date: .abbreviated, time: .shortened))\(textoDevolucion)",
                      systemImage: "arrow.uturn.backward.circle")
                    .font(.caption.weight(.semibold))
            }

            if coche.politica != .otra {
                Text("⛽ \(coche.politica.nombre). \(coche.politica.consejo)")
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
            }
            if !coche.seguro.isEmpty {
                Text("🛡️ \(coche.seguro)")
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
            }
            if !coche.notas.isEmpty {
                Text(coche.notas)
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
                    .lineLimit(3)
            }

            // Lo que costó y quién lo pagó.
            FilaPrecioReserva(reservaId: coche.id)

            if !coche.matricula.isEmpty || !coche.localizador.isEmpty {
                HStack(spacing: 8) {
                    if !coche.matricula.isEmpty {
                        BotonCopiar(etiqueta: "Matrícula", valor: coche.matricula)
                    }
                    if !coche.localizador.isEmpty {
                        BotonCopiar(etiqueta: "Loc", valor: coche.localizador)
                    }
                }
            }
            if recogida != nil || enlace != nil {
                HStack(spacing: 8) {
                    if let lugar = recogida {
                        BotonComoLlegar(lugar: lugar, titulo: "A la recogida")
                    }
                    if let enlace = enlace {
                        BotonEnlace(titulo: "Reserva", url: enlace)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// Botón pequeño bajo el coche: "📷 Fotos del coche (6)".
struct BotonFotosCoche: View {
    @Environment(Almacen.self) var almacen
    let coche: CocheAlquiler
    @Binding var hoja: HojaDetalle?

    var body: some View {
        let cuantas = almacen.billetesDe(reserva: coche.id).count
        Button {
            hoja = .fotosCoche(coche)
        } label: {
            Label(cuantas == 0 ? "Fotos del coche" : "Fotos del coche (\(cuantas))",
                  systemImage: cuantas == 0 ? "camera" : "camera.fill")
                .font(.caption.bold())
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint(cuantas == 0 ? Color.gray : Color.accentColor)
    }
}

// ============================================================================
// FORMULARIO (crear y editar)
// ============================================================================

struct FormularioCoche: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var dismiss

    let escapada: Escapada
    private let esNuevo: Bool
    private let vacio: Bool                                 // nuevo de verdad (no viene de Opciones)
    /// Cómo estaba al abrir el formulario: al guardar solo se manda lo que ha cambiado.
    private let original: CocheAlquiler?

    @State private var coche: CocheAlquiler
    @State private var precio = DatosPrecio()               // lo que costó (va a Gastos)
    @State private var textoRecogida: String
    @State private var sitioRecogida: LugarElegido?
    @State private var textoDevolucion: String
    @State private var sitioDevolucion: LugarElegido?
    @State private var horasPuestas = false

    /// `esBorrador`: viene relleno (desde Opciones) pero aún no está guardado.
    init(escapada: Escapada, existente: CocheAlquiler?, esBorrador: Bool = false) {
        self.escapada = escapada
        self.esNuevo = (existente == nil) || esBorrador
        self.vacio = existente == nil
        self.original = esBorrador ? nil : existente
        // Ya guardado: sus horas, con el reloj de allí (en un viaje sin zona, igual que siempre).
        var c = existente.map { esBorrador ? $0 : escapada.enReloj($0) } ?? CocheAlquiler()
        if existente == nil {
            c.escapadaId = escapada.id
            c.recogida = escapada.fechaInicio.conHora(10)
            c.devolucion = escapada.fechaFin.conHora(18)
        }
        _coche = State(initialValue: c)
        let r: LugarElegido? = {
            guard let lat = c.latRecogida, let lon = c.lonRecogida else { return nil }
            return LugarElegido(nombre: c.lugarRecogida, direccion: "", latitud: lat, longitud: lon)
        }()
        let d: LugarElegido? = {
            guard let lat = c.latDevolucion, let lon = c.lonDevolucion else { return nil }
            return LugarElegido(nombre: c.lugarDevolucion, direccion: "", latitud: lat, longitud: lon)
        }()
        _sitioRecogida = State(initialValue: r)
        _textoRecogida = State(initialValue: c.lugarRecogida)
        _sitioDevolucion = State(initialValue: d)
        _textoDevolucion = State(initialValue: c.lugarDevolucion)
    }

    private var puedeGuardar: Bool {
        precio.valido && coche.devolucion > coche.recogida
    }

    /// Pie de «Recogida» (con la nota de la hora del destino si hace falta).
    private var pieRecogida: String {
        let texto = "La oficina, el aeropuerto o la estación. Elegid el sitio en las sugerencias del mapa para tener «Cómo llegar»."
        guard let nota = escapada.notaHoraDestino else { return texto }
        return texto + " " + nota
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Coche") {
                    TextField("Empresa (ej: Hertz, Europcar, Goldcar…)", text: $coche.empresa)
                    TextField("Modelo o categoría (ej: Fiat 500 o similar)", text: $coche.modelo)
                    TextField("Matrícula (al recogerlo)", text: $coche.matricula)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                }

                Section {
                    DatePicker("Día y hora", selection: $coche.recogida)
                    CampoUbicacionPlan(texto: $textoRecogida, elegida: $sitioRecogida, escapada: escapada)
                } header: {
                    Text("Recogida")
                } footer: {
                    Text(pieRecogida)
                }

                Section {
                    DatePicker("Día y hora", selection: $coche.devolucion)
                    if coche.devolucion <= coche.recogida {
                        Text("⚠️ La devolución tiene que ser después de la recogida.")
                            .font(.caption)
                            .foregroundStyle(Tema.ambar)
                    }
                    Toggle("Se devuelve en el mismo sitio", isOn: $coche.mismoSitio)
                    if !coche.mismoSitio {
                        CampoUbicacionPlan(texto: $textoDevolucion, elegida: $sitioDevolucion, escapada: escapada)
                    }
                } header: {
                    Text("Devolución")
                }

                Section {
                    Picker("Combustible", selection: $coche.combustible) {
                        ForEach(PoliticaCombustible.allCases) { p in
                            Text(p.nombre).tag(p.rawValue)
                        }
                    }
                    TextField("Seguro y franquicia (ej: todo riesgo sin franquicia)", text: $coche.seguro, axis: .vertical)
                        .lineLimit(1...3)
                } header: {
                    Text("Condiciones")
                } footer: {
                    if !coche.politica.consejo.isEmpty {
                        Text(coche.politica.consejo)
                    }
                }

                Section("Reserva") {
                    TextField("Localizador o nº de reserva", text: $coche.localizador)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("Enlace de la reserva", text: $coche.urlReserva)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Notas (conductor, sillita, extras…)", text: $coche.notas, axis: .vertical)
                        .lineLimit(1...4)
                }

                SeccionPrecioReserva(datos: $precio, escapada: escapada)
            }
            .fondoPapel()
            .navigationTitle(esNuevo ? "Coche de alquiler" : "Editar coche")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if !precio.cargado {
                    precio = GastoDeReserva.datos(de: coche.id, almacen: almacen, miId: sesion.miId)
                }
                // Coche nuevo: horas según los vuelos o trenes del viaje.
                if vacio && !horasPuestas {
                    horasPuestas = true
                    let horas = CocheAlquiler.horasSugeridas(escapada, almacen: almacen)
                    coche.recogida = horas.recogida
                    coche.devolucion = horas.devolucion
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { guardar() }
                        .disabled(!puedeGuardar)
                }
            }
        }
    }

    private func guardar() {
        var c = escapada.deReloj(coche)         // las horas del formulario, como instantes de allí
        c.escapadaId = escapada.id
        c.empresa = c.empresa.recortado
        c.modelo = c.modelo.recortado
        c.matricula = c.matricula.recortado.uppercased()
        c.seguro = c.seguro.recortado
        c.localizador = c.localizador.recortado.uppercased()
        c.urlReserva = c.urlReserva.recortado
        c.notas = c.notas.recortado
        // Sitios: el elegido en el mapa (con su posición) o lo escrito tal cual.
        if let l = sitioRecogida {
            c.lugarRecogida = l.nombre
            c.latRecogida = l.latitud
            c.lonRecogida = l.longitud
        } else {
            c.lugarRecogida = textoRecogida.recortado
            c.latRecogida = nil
            c.lonRecogida = nil
        }
        if c.mismoSitio {
            c.lugarDevolucion = ""
            c.latDevolucion = nil
            c.lonDevolucion = nil
        } else if let l = sitioDevolucion {
            c.lugarDevolucion = l.nombre
            c.latDevolucion = l.latitud
            c.lonDevolucion = l.longitud
        } else {
            c.lugarDevolucion = textoDevolucion.recortado
            c.latDevolucion = nil
            c.lonDevolucion = nil
        }
        if c.creadoPorId.isEmpty { c.creadoPorId = sesion.miId }
        almacen.guardar(c, en: .coches, antes: original)
        // El precio va a Gastos como un gasto enlazado al coche.
        GastoDeReserva.guardar(
            precio, reservaId: c.id, escapadaId: escapada.id,
            concepto: c.empresa.isEmpty ? "Coche de alquiler" : "Coche de alquiler · \(c.empresa)",
            categoria: .transporte, fecha: c.recogida,
            almacen: almacen, miId: sesion.miId
        )
        dismiss()
    }
}

// ============================================================================
// FOTOS DEL COCHE (al recogerlo y al devolverlo)
// ============================================================================

struct FotosCocheView: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var dismiss

    let escapada: Escapada
    let coche: CocheAlquiler

    enum Momento: String, Identifiable {
        case recogida = "Recogida"
        case devolucion = "Devolución"
        var id: String { rawValue }
    }

    @State private var deRecogida: [PhotosPickerItem] = []
    @State private var deDevolucion: [PhotosPickerItem] = []
    @State private var camaraPara: Momento? = nil
    @State private var guardando = false
    @State private var abierta: Billete? = nil
    @State private var borrando: Billete? = nil
    @State private var fotoNoValida = false

    private var camaraDisponible: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    private func fotos(_ m: Momento) -> [Billete] {
        almacen.billetesDe(reserva: coche.id).filter { $0.titulo.hasPrefix(m.rawValue) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Fotografiad cada lado del coche, los golpes y arañazos que tenga, las llantas, el cuentakilómetros y el indicador de combustible. Quedan guardadas con la fecha y las veis los dos.")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                    if guardando {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Guardando…")
                                .font(.caption)
                                .foregroundStyle(Tema.tintaSuave)
                        }
                    }
                }
                seccion(.recogida)
                seccion(.devolucion)
            }
            .fondoPapel()
            .navigationTitle("Fotos del coche")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .onAppear {
                // Se descargan todas al abrir: así quedan guardadas para verlas sin conexión.
                for b in almacen.billetesDe(reserva: coche.id) { almacen.cargarBillete(b) }
            }
            .onChange(of: deRecogida) { _, items in procesar(items, .recogida) }
            .onChange(of: deDevolucion) { _, items in procesar(items, .devolucion) }
            .fullScreenCover(item: $camaraPara) { m in
                SelectorCamara(
                    alHacerFoto: { imagen in
                        if let datos = CompresorFotos.comprimir(imagen) {
                            guardar(datos, m, numero: fotos(m).count + 1)
                        } else {
                            fotoNoValida = true
                        }
                        camaraPara = nil
                    },
                    alCancelar: { camaraPara = nil },
                    frontal: false
                )
                .ignoresSafeArea()
            }
            .fullScreenCover(item: $abierta) { b in
                VisorBillete(billete: b)
            }
            .alert("No se pudo usar esa imagen", isPresented: $fotoNoValida) {
                Button("Vale", role: .cancel) {}
            } message: {
                Text("Prueba con otra foto.")
            }
            .confirmationDialog("¿Borrar esta foto?", isPresented: Binding(
                get: { borrando != nil },
                set: { if !$0 { borrando = nil } }
            ), titleVisibility: .visible) {
                Button("Borrar para los dos", role: .destructive) {
                    if let b = borrando { almacen.borrarBillete(b) }
                    borrando = nil
                }
                Button("Cancelar", role: .cancel) { borrando = nil }
            }
        }
    }

    @ViewBuilder
    private func seccion(_ m: Momento) -> some View {
        let lista = fotos(m)
        Section {
            PhotosPicker(selection: m == .recogida ? $deRecogida : $deDevolucion, maxSelectionCount: 12, matching: .images) {
                Label("Elegir de la galería", systemImage: "photo.on.rectangle")
            }
            if camaraDisponible {
                Button {
                    camaraPara = m
                } label: {
                    Label("Hacer una foto", systemImage: "camera.fill")
                }
            }
            if lista.isEmpty {
                Text("Todavía no hay fotos.")
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                    ForEach(lista) { b in
                        MiniaturaBillete(billete: b)
                            .onTapGesture { abierta = b }
                            .contextMenu {
                                Button(role: .destructive) {
                                    borrando = b
                                } label: {
                                    Label("Borrar", systemImage: "trash")
                                }
                            }
                    }
                }
                .padding(.vertical, 6)
            }
        } header: {
            Text(m == .recogida ? "Al recogerlo (\(lista.count))" : "Al devolverlo (\(lista.count))")
        } footer: {
            if m == .recogida {
                Text("Si veis un golpe que no está en el papel de la entrega, que lo apunten antes de salir.")
            } else {
                Text("En la devolución, mejor con alguien de la oficina delante. Si la dejáis sin nadie, estas fotos son vuestra prueba.")
            }
        }
    }

    private func procesar(_ items: [PhotosPickerItem], _ m: Momento) {
        guard !items.isEmpty else { return }
        guardando = true
        let base = fotos(m).count
        Task {
            var n = base
            for item in items {
                if let datos = await CompresorFotos.datos(de: item) {
                    n += 1
                    guardar(datos, m, numero: n)
                } else {
                    fotoNoValida = true
                }
            }
            guardando = false
            if m == .recogida { deRecogida = [] } else { deDevolucion = [] }
        }
    }

    /// "Recogida · 3 dic 2026, 10:15 · 2"
    private func guardar(_ datos: Data, _ m: Momento, numero: Int) {
        let cuando = Date().formatted(date: .abbreviated, time: .shortened)
        almacen.guardarBillete(datos, reservaId: coche.id, escapadaId: escapada.id,
                               titulo: "\(m.rawValue) · \(cuando) · \(numero)", miId: sesion.miId)
    }
}
