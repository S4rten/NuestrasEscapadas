import Foundation
import SwiftUI
import UIKit
import UserNotifications

// ============================================================================
// AVISOS EN EL iPHONE (notificaciones locales)
// Las programa cada iPhone por su cuenta a partir de los datos sincronizados,
// así que no necesitan servidor ni la cuenta de desarrollador de pago.
// Cada vez que cambia algo (un vuelo, un plan, la maleta…) se reprograman todas.
// ============================================================================

enum ClaveAviso {
    static let activados = "avisos_activados"
    static let cuentaAtras = "avisos_cuenta_atras"
    static let reservas = "avisos_reservas"
    static let planes = "avisos_planes"
    static let fechas = "avisos_fechas"
    static let maleta = "avisos_maleta"
    static let regalos = "avisos_regalos"
    /// Planes de un día (PlanesSueltos.swift): la víspera y 1 h antes.
    static let planesDia = "avisos_planes_dia"
    /// El anuario («Vuestro año en escapadas») el 31 de diciembre.
    static let anuario = "avisos_anuario"
}

/// Adónde lleva un aviso al tocarlo. Va en el aviso como texto («escapada|<id>|Reservas»).
enum DestinoAviso: Equatable {
    case anuario
    case escapada(String, PestanaDetalle)
    case plan(String)

    var texto: String {
        switch self {
        case .anuario: return "anuario"
        case .escapada(let id, let pestana): return "escapada|\(id)|\(pestana.rawValue)"
        case .plan(let id): return "plan|\(id)"
        }
    }

    init?(texto: String) {
        let partes = texto.components(separatedBy: "|")
        switch partes.first {
        case "anuario":
            self = .anuario
        case "escapada":
            guard partes.count == 3, !partes[1].isEmpty else { return nil }
            self = .escapada(partes[1], PestanaDetalle(rawValue: partes[2]) ?? .plan)
        case "plan":
            guard partes.count == 2, !partes[1].isEmpty else { return nil }
            self = .plan(partes[1])
        default:
            return nil
        }
    }
}

/// La ficha de una escapada que hay que abrir, y en qué pestaña.
struct AperturaEscapada: Equatable {
    let id: String
    let pestana: PestanaDetalle
}

/// Un aviso calculado aparte (para poder probarlo): planes de un día y el anuario.
struct AvisoCalculado: Equatable {
    let id: String
    let fecha: Date
    let titulo: String
    let cuerpo: String
    /// Qué abrir al tocarlo («anuario»).
    var abrir: String? = nil
}

@MainActor
final class Avisos: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let compartido = Avisos()

    @Published private(set) var permiso: UNAuthorizationStatus = .notDetermined
    /// Se ha tocado el aviso del anuario: la app abre «Vuestro año en escapadas».
    @Published var abrirAnuario = false
    /// Se ha tocado el aviso de una escapada: se abre su ficha en esa pestaña.
    @Published var escapadaPendiente: AperturaEscapada? = nil
    /// Se ha tocado el aviso de un plan de un día: se abre ese plan (Próximas).
    @Published var planPendiente: String? = nil
    /// El aviso tocado es de otro espacio de este iPhone: RaizView cambia a ese espacio.
    @Published var espacioPendiente: String? = nil

    /// Lleva a donde dice el aviso tocado.
    func abrir(_ destino: DestinoAviso) {
        switch destino {
        case .anuario: abrirAnuario = true
        case .escapada(let id, let pestana): escapadaPendiente = AperturaEscapada(id: id, pestana: pestana)
        case .plan(let id): planPendiente = id
        }
    }

    private let centro = UNUserNotificationCenter.current()
    private let prefijo = "escapadas."
    /// iOS permite como mucho 64 avisos pendientes por app.
    private let maximo = 60

    private override init() {
        super.init()
    }

    /// Se llama al arrancar: muestra los avisos también con la app abierta.
    func configurar() {
        centro.delegate = self
        Task { await actualizarPermiso() }
    }

    func actualizarPermiso() async {
        let ajustes = await centro.notificationSettings()
        permiso = ajustes.authorizationStatus
    }

    /// Pide permiso la primera vez. Devuelve true si se pueden mandar avisos.
    @discardableResult
    func pedirPermiso() async -> Bool {
        await actualizarPermiso()
        if permiso == .notDetermined {
            _ = try? await centro.requestAuthorization(options: [.alert, .sound, .badge])
            await actualizarPermiso()
        }
        return permiso == .authorized || permiso == .provisional || permiso == .ephemeral
    }

    private func activo(_ clave: String) -> Bool {
        let d = UserDefaults.standard
        if d.object(forKey: clave) == nil { return true }
        return d.bool(forKey: clave)
    }

    // MARK: Programación

    /// (No es privado para poder probarlo.)
    struct Aviso {
        let id: String
        let fecha: Date
        let titulo: String
        let cuerpo: String
        var abrir: String? = nil
        /// Hora fija de un sitio (planes de un viaje con zona): llega a su hora aunque el
        /// iPhone cambie de zona. nil: a esa hora del iPhone, esté donde esté (como siempre).
        var zona: TimeZone? = nil
    }

    /// Borra los avisos de la app y vuelve a programarlos con los datos actuales.
    func reprogramar(almacen: Almacen, miId: String) async {
        // Cada espacio tiene los suyos («escapadas.@<código>.…»): al cambiar de espacio
        // no se pierden los avisos de los otros.
        let codigo = almacen.codigoActual
        guard !codigo.isEmpty else { return }
        let deEspacio = Avisos.prefijoEspacio(codigo)
        let pendientes = await centro.pendingNotificationRequests()
        let nuestros = pendientes.map { $0.identifier }
            .filter { Avisos.esDeEsteEspacio($0, prefijoGeneral: prefijo, prefijoEspacio: deEspacio) }
        centro.removePendingNotificationRequests(withIdentifiers: nuestros)

        guard activo(ClaveAviso.activados) else { return }

        let ahora = Date()
        let candidatos = construirAvisos(almacen: almacen, miId: miId)
            .filter { $0.fecha > ahora }
            .sorted { $0.fecha < $1.fecha }
        // iOS guarda como mucho 64 avisos por app (entre todos los espacios). Los de los otros
        // espacios solo se vuelven a programar al abrirlos, así que este no los echa: usa lo que
        // dejan libre y, como poco, su parte del tope.
        let propiosAntes = Set(nuestros)
        let deOtros: [AvisoPendiente] = pendientes.compactMap { p in
            guard p.identifier.hasPrefix(prefijo), !propiosAntes.contains(p.identifier),
                  let espacio = Avisos.espacioDelAviso(p.identifier) else { return nil }
            let fecha = (p.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .distantFuture
            return AvisoPendiente(id: p.identifier, espacio: espacio, fecha: fecha)
        }
        let cupo = Avisos.cupo(maximo: maximo, otros: deOtros.count,
                               espacios: Set(deOtros.map(\.espacio)).count + 1)
        let lista = candidatos.prefix(cupo)
        // Si con su parte aún no cabe todo, se quitan los más lejanos de los otros espacios
        // (solo lo que pasa de la parte de cada uno).
        let sobran = Avisos.otrosQueSobran(deOtros, propios: lista.count, maximo: maximo)
        if !sobran.isEmpty { centro.removePendingNotificationRequests(withIdentifiers: sobran) }
        // El permiso se pide en el momento justo: cuando ya hay algo que avisar (al crear
        // el primer viaje, plan o fecha especial), no nada más abrir la app.
        guard !lista.isEmpty else {
            await actualizarPermiso()
            return
        }
        guard await pedirPermiso() else { return }

        for aviso in lista {
            let contenido = UNMutableNotificationContent()
            contenido.title = aviso.titulo
            contenido.body = aviso.cuerpo
            contenido.sound = .default
            var info: [String: String] = ["espacio": codigo]
            if let abrir = aviso.abrir { info["abrir"] = abrir }
            contenido.userInfo = info
            var cal = Calendar.current
            if let zona = aviso.zona { cal.timeZone = zona }
            var partes = cal.dateComponents([.year, .month, .day, .hour, .minute], from: aviso.fecha)
            if let zona = aviso.zona { partes.timeZone = zona }      // hora fija de allí
            let disparador = UNCalendarNotificationTrigger(dateMatching: partes, repeats: false)
            let peticion = UNNotificationRequest(identifier: deEspacio + aviso.id, content: contenido, trigger: disparador)
            try? await centro.add(peticion)
        }
    }

    /// Al salir de un espacio: sus avisos ya no tienen que llegar a este iPhone.
    func quitarAvisos(deEspacio codigo: String) async {
        guard !codigo.isEmpty else { return }
        let deEspacio = Avisos.prefijoEspacio(codigo)
        let pendientes = await centro.pendingNotificationRequests()
        let suyos = pendientes.map { $0.identifier }.filter { $0.hasPrefix(deEspacio) }
        centro.removePendingNotificationRequests(withIdentifiers: suyos)
    }

    /// Todos los avisos que tocan con los datos actuales (sin filtrar los ya pasados).
    func construirAvisos(almacen: Almacen, miId: String) -> [Aviso] {
        var avisos: [Aviso] = []
        let cal = Calendar.current
        func a(_ dia: Date, hora: Int, minuto: Int = 0) -> Date {
            cal.date(bySettingHour: hora, minute: minuto, second: 0, of: dia) ?? dia
        }

        let futuras = almacen.escapadas.filter { !$0.yaVivida }

        /// Al tocarlos, los avisos de esta escapada abren su ficha en la pestaña que toca.
        func llevarALaFicha(desde: Int, _ escapadaId: String) {
            for i in desde..<avisos.count where avisos[i].abrir == nil {
                avisos[i].abrir = DestinoAviso.escapada(escapadaId, Self.pestana(paraAviso: avisos[i].id)).texto
            }
        }

        for e in futuras {
            let desde = avisos.count
            defer { llevarALaFicha(desde: desde, e.id) }
            let oculta = e.sorpresaOculta(para: miId)
            let nombre = oculta ? "vuestro plan sorpresa 🎁" : "\(e.icono) \(e.titulo)"
            let inicio = e.fechaInicio.inicioDelDia

            // Cuenta atrás
            if activo(ClaveAviso.cuentaAtras) {
                avisos.append(Aviso(
                    id: "cuenta7-\(e.id)",
                    fecha: a(inicio.sumando(dias: -7), hora: 10),
                    titulo: "¡Falta una semana!",
                    cuerpo: "En 7 días empieza \(nombre)."
                ))
                avisos.append(Aviso(
                    id: "cuenta1-\(e.id)",
                    fecha: a(inicio.sumando(dias: -1), hora: 10),
                    titulo: "¡Mañana os vais! ✈️",
                    cuerpo: "Mañana empieza \(nombre). ¿Lo tenéis todo?"
                ))
            }

            // Maleta: 2 días antes, si queda algo por marcar (lo mío o lo de los dos)
            if activo(ClaveAviso.maleta) {
                let pendientes = almacen.checklistDe(e.id).filter {
                    !$0.completado && ($0.asignadoAId.isEmpty || $0.asignadoAId == miId)
                }
                if !pendientes.isEmpty {
                    avisos.append(Aviso(
                        id: "maleta-\(e.id)",
                        fecha: a(inicio.sumando(dias: -2), hora: 20),
                        titulo: "🧳 Maleta",
                        cuerpo: "Tenéis \(pendientes.count) \(pendientes.count == 1 ? "cosa" : "cosas") sin marcar en la lista de \(nombre)."
                    ))
                }
            }

            // Empresa: visados sin resolver, 30, 14 y 7 días antes (Empresa.swift). Al gestor,
            // los de todo el equipo; a cada viajero, el suyo.
            if almacen.capacidades.visados {
                let soloMio = !almacen.soyGestor
                let pendientes = almacen.visadosSinResolver(e, soloMio: soloMio)
                for v in CuentasVisados.avisos(escapadaId: e.id, nombre: nombre, inicio: e.fechaInicio,
                                               pendientes: pendientes, soloMio: soloMio, ahora: Date()) {
                    avisos.append(Aviso(id: v.id, fecha: v.fecha, titulo: v.titulo, cuerpo: v.cuerpo))
                }
            }

            // Lo que sigue destapa el destino: nunca para una sorpresa oculta.
            if oculta { continue }

            if activo(ClaveAviso.reservas) {
                // Viaje con zona: las reservas dicen la hora de allí y llegan a su hora aunque el
                // iPhone cambie de zona (ZonaHoraria.swift). Sin zona, todo como siempre.
                let zonaViaje = e.zonaSiTiene
                for v in almacen.vuelosDe(e.id) {
                    let detalle = [v.aerolinea, v.numeroVuelo, v.terminalPuerta].filter { !$0.isEmpty }.joined(separator: " · ")
                    avisos.append(Aviso(
                        id: "vuelo-\(v.id)",
                        fecha: v.fechaHoraSalida.addingTimeInterval(-3 * 3600),
                        titulo: "✈️ Vuelo \(v.origen) → \(v.destino) en 3 h",
                        cuerpo: "Sale a las \(v.horaSalidaLocal) (hora local).\(detalle.isEmpty ? "" : " \(detalle)")",
                        zona: zonaViaje
                    ))
                }
                for t in almacen.trenesDe(e.id) {
                    avisos.append(Aviso(
                        id: "tren-\(t.id)",
                        fecha: t.fechaHoraSalida.addingTimeInterval(-2 * 3600),
                        titulo: "🚂 Tren a \(t.estacionDestino) en 2 h",
                        cuerpo: "Sale de \(t.estacionOrigen) a las \(e.textoHora(t.fechaHoraSalida)) (\(t.operadora)).",
                        zona: zonaViaje
                    ))
                }
                for h in almacen.alojamientosDe(e.id) {
                    let nombreAloj = h.nombre.isEmpty ? "el alojamiento" : h.nombre
                    avisos.append(Aviso(
                        id: "checkin-\(h.id)",
                        fecha: h.entrada.addingTimeInterval(-3600),
                        titulo: "🔑 Check-in en 1 h",
                        cuerpo: "Entrada en \(nombreAloj) a las \(e.textoHora(h.entrada)).",
                        zona: zonaViaje
                    ))
                    avisos.append(Aviso(
                        id: "checkout-\(h.id)",
                        fecha: h.salida.addingTimeInterval(-2 * 3600),
                        titulo: "🧳 Check-out en 2 h",
                        cuerpo: "Hay que dejar \(nombreAloj) a las \(e.textoHora(h.salida)).",
                        zona: zonaViaje
                    ))
                }
                // Entradas y tours con hora (museos, free tours…): 1 h antes.
                for en in almacen.entradasDe(e.id) where en.conFecha && en.conHora {
                    let hora = e.textoHora(en.fecha)
                    let donde = en.direccion.isEmpty ? "" : " · \(en.direccion)"
                    avisos.append(Aviso(
                        id: "ticket-\(en.id)",
                        fecha: en.fecha.addingTimeInterval(-3600),
                        titulo: "\(en.tipoEntrada.emoji) \(en.nombreVisible) en 1 h",
                        cuerpo: "\(en.tipoEntrada.esTour ? "Quedada" : "Entrada") a las \(hora)\(donde).",
                        zona: zonaViaje
                    ))
                }
                // Coche de alquiler (CocheAlquiler.swift): recogerlo (1 h antes) y devolverlo (2 h antes).
                for c in almacen.cochesDe(e.id) {
                    let horaR = e.textoHora(c.recogida)
                    let horaD = e.textoHora(c.devolucion)
                    let dondeR = c.lugarRecogida.isEmpty ? "" : " en \(c.lugarRecogida)"
                    let dondeD = c.sitioDevolucion.isEmpty ? "" : " en \(c.sitioDevolucion)"
                    avisos.append(Aviso(
                        id: "cocheR-\(c.id)",
                        fecha: c.recogida.addingTimeInterval(-3600),
                        titulo: "🚗 Recoger el coche en 1 h",
                        cuerpo: "\(c.nombreVisible) a las \(horaR)\(dondeR). Al recogerlo, haced fotos del coche desde la app.",
                        zona: zonaViaje
                    ))
                    avisos.append(Aviso(
                        id: "cocheD-\(c.id)",
                        fecha: c.devolucion.addingTimeInterval(-2 * 3600),
                        titulo: "🔑 Devolver el coche en 2 h",
                        cuerpo: "A las \(horaD)\(dondeD).\(c.politica == .lleno ? " Antes, llenad el depósito." : "") Haced fotos al dejarlo.",
                        zona: zonaViaje
                    ))
                }
            }

            // Regalos y encargos (Regalos.swift): el penúltimo día a las 18:00 (o el único día
            // a las 10:00), si queda alguno sin comprar.
            if activo(ClaveAviso.regalos) && almacen.capacidades.regalos {
                let faltan = almacen.regalosDe(e.id).filter { !$0.comprado }
                if !faltan.isEmpty {
                    let cuando = e.totalDias >= 2
                        ? a(e.fechaParaDia(e.totalDias - 1), hora: 18)
                        : a(e.fechaParaDia(1), hora: 10)
                    avisos.append(Aviso(
                        id: "regalos-\(e.id)",
                        fecha: cuando,
                        titulo: "🎁 Quedan regalos por comprar",
                        cuerpo: "Os \(faltan.count == 1 ? "falta 1 regalo" : "faltan \(faltan.count) regalos"): \(Regalos.textoPersonas(faltan)).\(e.totalDias >= 2 ? " Mañana es el último día." : "")"
                    ))
                }
            }

            if activo(ClaveAviso.planes) {
                for act in almacen.actividadesDe(e.id) where !act.completada {
                    if act.todoElDia {
                        avisos.append(Aviso(
                            id: "plan-\(act.id)",
                            fecha: a(e.fechaParaDia(act.dia), hora: 8, minuto: 30),
                            titulo: "🌞 Hoy toca: \(act.nombreSitio)",
                            cuerpo: "Plan para todo el día. ¡A disfrutar!"
                        ))
                    } else if let hora = act.hora {
                        avisos.append(Aviso(
                            id: "plan-\(act.id)",
                            fecha: hora.addingTimeInterval(-30 * 60),
                            titulo: "📍 En 30 min: \(act.nombreSitio)",
                            cuerpo: "A las \(e.textoHora(hora)).",
                            zona: e.zonaHoraria.isEmpty ? nil : e.zona
                        ))
                    }
                }
            }
        }

        // Planes de un día (teatro, cine…): la víspera a las 20:00 y, el mismo día,
        // 1 h antes si tiene hora o a las 9:00 si no.
        // Un plan sorpresa sale tapado para quien no lo ha preparado, y además le llega
        // un aviso justo cuando se desvela.
        if activo(ClaveAviso.planesDia) {
            for real in almacen.planes where !real.yaPasado {
                let p = real.paraVer(miId: miId)
                for aviso in Self.avisosPlan(p) {
                    avisos.append(Aviso(id: aviso.id, fecha: aviso.fecha, titulo: aviso.titulo, cuerpo: aviso.cuerpo,
                                        abrir: DestinoAviso.plan(p.id).texto))
                }
                if p.tapado, let x = Self.avisoRevelacion(real) {
                    avisos.append(Aviso(id: x.id, fecha: x.fecha, titulo: x.titulo, cuerpo: x.cuerpo,
                                        abrir: DestinoAviso.plan(p.id).texto))
                }
            }
        }

        // El anuario: el 31 de diciembre a las 19:00, si ese año ha habido alguna escapada.
        if activo(ClaveAviso.anuario) && almacen.capacidades.pasaporteYAnuario {   // Capacidades.swift
            let visibles = almacen.escapadas.filter { !$0.sorpresaOculta(para: miId) }
            if let x = Self.avisoAnuario(escapadas: visibles) {
                avisos.append(Aviso(id: x.id, fecha: x.fecha, titulo: x.titulo, cuerpo: x.cuerpo, abrir: x.abrir))
            }
        }

        // Fechas especiales
        if activo(ClaveAviso.fechas) {
            for f in almacen.fechasEspeciales {
                guard let proxima = f.proximaOcurrencia() else { continue }
                let nombre = "\(f.emoji) \(f.titulo)"
                avisos.append(Aviso(
                    id: "fecha21-\(f.id)",
                    fecha: a(proxima.sumando(dias: -21), hora: 10),
                    titulo: "Faltan 3 semanas: \(nombre)",
                    cuerpo: "¿Y si planeáis una escapada para celebrarlo?"
                ))
                avisos.append(Aviso(
                    id: "fecha1-\(f.id)",
                    fecha: a(proxima.sumando(dias: -1), hora: 10),
                    titulo: "Mañana: \(nombre)",
                    cuerpo: "No se te olvide 😉"
                ))
                let anos = f.anosQueSeCumplen()
                avisos.append(Aviso(
                    id: "fecha0-\(f.id)",
                    fecha: a(proxima, hora: 9),
                    titulo: "¡Hoy es el día! \(nombre)",
                    cuerpo: anos.map { "Se cumplen \($0) \($0 == 1 ? "año" : "años"). ❤️" } ?? "❤️"
                ))
            }
        }

        // La app caduca (firma gratuita de 7 días, CaducidadFirma.swift): el día antes a las
        // 10:00 y, si da tiempo a reinstalarla, también ese mismo día a las 10:00.
        if let caduca = FirmaApp.caducidad {
            let hora = caduca.formatted(date: .omitted, time: .shortened)
            let aLas = cal.component(.hour, from: caduca) == 1 ? "a la \(hora)" : "a las \(hora)"
            avisos.append(Aviso(
                id: "firma-1",
                fecha: a(caduca.inicioDelDia.sumando(dias: -1), hora: 10),
                titulo: "📲 La app caduca mañana",
                cuerpo: "Caduca mañana \(aLas). Reinstálala antes con Sideloadly, encima de la que tienes (sin borrarla)."
            ))
            let mismoDia = a(caduca.inicioDelDia, hora: 10)
            if caduca.timeIntervalSince(mismoDia) >= 3 * 3600 {
                avisos.append(Aviso(
                    id: "firma-0",
                    fecha: mismoDia,
                    titulo: "📲 La app caduca hoy \(aLas)",
                    cuerpo: "Reinstálala antes con Sideloadly, encima de la que tienes (sin borrarla)."
                ))
            }
        }

        return avisos
    }

    /// Los avisos de un plan de un día (aparte para poder probarlos).
    nonisolated static func avisosPlan(_ p: PlanSuelto) -> [AvisoCalculado] {
        let cal = Calendar.current
        let dia = p.fecha.inicioDelDia
        let nombre = "\(p.emoji) \(p.titulo)"
        let hora = p.fecha.formatted(date: .omitted, time: .shortened)
        let lugar = p.lugar.recortado
        let donde = lugar.isEmpty ? "" : " en \(lugar)"
        let vispera = cal.date(bySettingHour: 20, minute: 0, second: 0, of: dia.sumando(dias: -1)) ?? dia
        var lista = [AvisoCalculado(
            id: "suelto1-\(p.id)",
            fecha: vispera,
            titulo: "Mañana: \(nombre)",
            cuerpo: p.conHora ? "A las \(hora)\(donde). ¡Que lo disfrutéis!" : "Mañana toca plan\(donde). ¡Que lo disfrutéis!"
        )]
        if p.conHora {
            lista.append(AvisoCalculado(
                id: "suelto0-\(p.id)",
                fecha: p.fecha.addingTimeInterval(-3600),
                titulo: "\(nombre) en 1 h",
                cuerpo: "A las \(hora)\(donde)."
            ))
        } else {
            lista.append(AvisoCalculado(
                id: "suelto0-\(p.id)",
                fecha: cal.date(bySettingHour: 9, minute: 0, second: 0, of: dia) ?? dia,
                titulo: "Hoy: \(nombre)",
                cuerpo: "¡Hoy toca plan\(donde)! A disfrutar."
            ))
        }
        return lista
    }

    /// La pestaña de la ficha que abre cada aviso de una escapada (por cómo empieza su id).
    nonisolated static func pestana(paraAviso id: String) -> PestanaDetalle {
        let reservas = ["vuelo-", "tren-", "checkin-", "checkout-", "ticket-", "cocheR-", "cocheD-"]
        if reservas.contains(where: { id.hasPrefix($0) }) { return .reservas }
        if id.hasPrefix("maleta-") || id.hasPrefix("regalos-") { return .lista }
        return .plan                                   // cuenta atrás y planes del día
    }

    /// «🎁 ¡Ya podéis ver el plan sorpresa!», justo cuando se desvela. No dice cuál es
    /// (el aviso se programa mientras aún es secreto).
    nonisolated static func avisoRevelacion(_ p: PlanSuelto) -> AvisoCalculado? {
        guard p.esSorpresa else { return nil }
        return AvisoCalculado(
            id: "sorpresa-\(p.id)",
            fecha: p.momentoRevelacion,
            titulo: "🎁 ¡Sorpresa desvelada!",
            cuerpo: "Ya podéis ver qué plan es. Tocad para verlo."
        )
    }

    /// «Ya está vuestro 2026 en escapadas», el 31 de diciembre de este año a las 19:00,
    /// si alguna escapada empieza este año. Nil si no hay ninguna.
    nonisolated static func avisoAnuario(escapadas: [Escapada], hoy: Date = Date()) -> AvisoCalculado? {
        let cal = Calendar.current
        let ano = cal.component(.year, from: hoy)
        let delAno = escapadas.filter { cal.component(.year, from: $0.fechaInicio) == ano }
        guard !delAno.isEmpty,
              let fecha = cal.date(from: DateComponents(year: ano, month: 12, day: 31, hour: 19)) else { return nil }
        let n = delAno.count
        return AvisoCalculado(
            id: "anuario-\(ano)",
            fecha: fecha,
            titulo: "📖 Ya está vuestro \(ano) en escapadas",
            cuerpo: "\(n) \(n == 1 ? "escapada" : "escapadas") este año. Tocad para ver vuestro anuario y compartirlo.",
            abrir: "anuario"
        )
    }

    // MARK: Delegado (avisos también con la app abierta)

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    /// Al tocar un aviso: el del anuario abre «Vuestro año en escapadas».
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        let abrir = info["abrir"] as? String
        let espacio = info["espacio"] as? String
        Task { @MainActor in
            if let espacio = espacio, !espacio.isEmpty { Avisos.compartido.espacioPendiente = espacio }
            if let destino = abrir.flatMap(DestinoAviso.init(texto:)) { Avisos.compartido.abrir(destino) }
        }
        completionHandler()
    }

    /// «escapadas.@<código>.»: el principio de los avisos de un espacio.
    nonisolated static func prefijoEspacio(_ codigo: String) -> String {
        "escapadas.@\(codigo)."
    }

    /// Los avisos que se quitan al reprogramar un espacio: los suyos y los de antes de
    /// haber varios espacios («escapadas.vuelo-…», sin código), que eran del único que había.
    nonisolated static func esDeEsteEspacio(_ id: String, prefijoGeneral: String, prefijoEspacio: String) -> Bool {
        guard id.hasPrefix(prefijoGeneral) else { return false }
        if id.hasPrefix(prefijoEspacio) { return true }
        return !id.hasPrefix(prefijoGeneral + "@")
    }

    // MARK: El tope de 64 avisos, repartido entre espacios

    /// Un aviso ya programado de otro espacio.
    struct AvisoPendiente: Equatable {
        let id: String
        let espacio: String
        let fecha: Date
    }

    /// «escapadas.@K7QM-X2PD-9TRW.vuelo-1» → «K7QM-X2PD-9TRW» (nil si no es de un espacio).
    nonisolated static func espacioDelAviso(_ id: String) -> String? {
        let inicio = "escapadas.@"
        guard id.hasPrefix(inicio) else { return nil }
        let resto = id.dropFirst(inicio.count)
        guard let punto = resto.firstIndex(of: "."), punto > resto.startIndex else { return nil }
        return String(resto[resto.startIndex..<punto])
    }

    /// Cuántos avisos puede programar el espacio abierto: lo que dejan libre los demás,
    /// pero nunca menos de su parte (el tope repartido entre los espacios con avisos).
    nonisolated static func cupo(maximo: Int, otros: Int, espacios: Int) -> Int {
        let parte = maximo / max(1, espacios)
        return max(0, min(maximo, max(maximo - otros, parte)))
    }

    /// Avisos de otros espacios que hay que quitar para no pasar del tope: de cada espacio,
    /// solo los que pasan de su parte, empezando por los más lejanos.
    nonisolated static func otrosQueSobran(_ otros: [AvisoPendiente], propios: Int, maximo: Int) -> [String] {
        let exceso = otros.count + propios - maximo
        guard exceso > 0 else { return [] }
        let parte = maximo / (Set(otros.map(\.espacio)).count + 1)
        var quitables: [AvisoPendiente] = []
        for grupo in Dictionary(grouping: otros, by: \.espacio).values {
            let ordenados = grupo.sorted { $0.fecha < $1.fecha }
            if ordenados.count > parte { quitables += ordenados[parte...] }
        }
        return quitables.sorted { $0.fecha > $1.fecha }.prefix(exceso).map(\.id)
    }
}

extension Almacen {
    /// Resumen de todo lo que afecta a los avisos: si cambia, se reprograman.
    /// Es un número hecho con los mismos datos de antes (más rápido que juntar un texto enorme
    /// cada vez que cambia algo).
    var firmaAvisos: Int {
        var h = Hasher()
        for e in escapadas {
            h.combine("e"); h.combine(e.id); h.combine(e.fechaInicio); h.combine(e.titulo)
            h.combine(e.esSorpresa); h.combine(e.diasRevelarAntes); h.combine(e.zonaHoraria)
        }
        for v in vuelos { h.combine("v"); h.combine(v.id); h.combine(v.fechaHoraSalida); h.combine(v.terminalPuerta) }
        for t in trenes { h.combine("t"); h.combine(t.id); h.combine(t.fechaHoraSalida) }
        for aloj in alojamientos { h.combine("h"); h.combine(aloj.id); h.combine(aloj.entrada); h.combine(aloj.salida) }
        for en in entradas {
            h.combine("n"); h.combine(en.id); h.combine(en.fecha); h.combine(en.conFecha)
            h.combine(en.conHora); h.combine(en.nombre)
        }
        for a in actividades {
            h.combine("a"); h.combine(a.id); h.combine(a.hora); h.combine(a.todoElDia)
            h.combine(a.completada); h.combine(a.dia)
        }
        for f in fechasEspeciales { h.combine("f"); h.combine(f.id); h.combine(f.fecha); h.combine(f.titulo) }
        for p in planes {
            h.combine("p"); h.combine(p.id); h.combine(p.fecha); h.combine(p.conHora)
            h.combine(p.titulo); h.combine(p.emoji); h.combine(p.lugar); h.combine(p.notas)
            h.combine(p.esSorpresa); h.combine(p.horasRevelarAntes); h.combine(p.pistaSorpresa)
        }
        // Al desvelarse una sorpresa, sus avisos pasan a decir qué plan es.
        for p in sorpresasOcultas { h.combine("s"); h.combine(p.id) }
        h.combine(checklist.filter { !$0.completado }.count)
        // Cada día nuevo se reprograman (y, al cambiar de año, entra el anuario del año nuevo).
        h.combine(dia)
        for r in regalos { h.combine("r"); h.combine(r.id); h.combine(r.comprado); h.combine(r.paraQuien) }
        for c in coches {
            h.combine("c"); h.combine(c.id); h.combine(c.recogida); h.combine(c.devolucion)
            h.combine(c.combustible); h.combine(c.lugarRecogida); h.combine(c.empresa)
        }
        // Empresa: quién viaja, el estado de cada visado y si este iPhone es gestor.
        h.combine(esEmpresa); h.combine(soyGestor)
        for e in escapadas where esEmpresa { h.combine("x"); h.combine(e.id); h.combine(e.viajeros) }
        for v in visados { h.combine("z"); h.combine(v.id); h.combine(v.estado) }
        h.combine(miembros.count)
        return h.finalize()
    }
}

/// Ajustes de los avisos (sección dentro de Ajustes).
struct SeccionAjustesAvisos: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @ObservedObject private var avisos = Avisos.compartido

    @AppStorage(ClaveAviso.activados) private var activados = true
    @AppStorage(ClaveAviso.cuentaAtras) private var cuentaAtras = true
    @AppStorage(ClaveAviso.reservas) private var reservas = true
    @AppStorage(ClaveAviso.planes) private var planes = true
    @AppStorage(ClaveAviso.fechas) private var fechas = true
    @AppStorage(ClaveAviso.maleta) private var maleta = true
    @AppStorage(ClaveAviso.regalos) private var regalos = true
    @AppStorage(ClaveAviso.planesDia) private var planesDia = true
    @AppStorage(ClaveAviso.anuario) private var anuario = true

    var body: some View {
        Section {
            Toggle("Avisos en este iPhone", isOn: $activados)
            if activados {
                if avisos.permiso == .denied {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Label("Los avisos están bloqueados. Toca para activarlos en Ajustes de iOS.", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(Tema.ambar)
                    }
                }
                Toggle("⏳ Cuenta atrás (7 días y 1 día antes)", isOn: $cuentaAtras)
                Toggle("✈️ Vuelos, trenes, check-in y entradas", isOn: $reservas)
                Toggle("📍 Planes del día", isOn: $planes)
                Toggle("🎭 Planes de un día (la víspera y 1 h antes)", isOn: $planesDia)
                Toggle("🧳 Maleta pendiente", isOn: $maleta)
                Toggle("🎁 Regalos sin comprar", isOn: $regalos)
                Toggle("💝 Fechas especiales", isOn: $fechas)
                Toggle("📖 Vuestro año en escapadas (31 de diciembre)", isOn: $anuario)
            }
        } header: {
            Text("Avisos")
        } footer: {
            Text("Cada uno elige sus avisos en su iPhone. Nunca destapan el destino de una sorpresa.")
        }
        .onChange(of: [activados, cuentaAtras, reservas, planes, fechas, maleta, regalos, planesDia, anuario]) { _, _ in
            Task { await avisos.reprogramar(almacen: almacen, miId: sesion.miId) }
        }
        .task { await avisos.actualizarPermiso() }
    }
}
