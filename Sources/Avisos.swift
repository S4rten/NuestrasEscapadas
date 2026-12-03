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
    }

    /// Borra los avisos de la app y vuelve a programarlos con los datos actuales.
    func reprogramar(almacen: Almacen, miId: String) async {
        let pendientes = await centro.pendingNotificationRequests()
        let nuestros = pendientes.map { $0.identifier }.filter { $0.hasPrefix(prefijo) }
        centro.removePendingNotificationRequests(withIdentifiers: nuestros)

        guard activo(ClaveAviso.activados) else { return }

        let ahora = Date()
        let lista = construirAvisos(almacen: almacen, miId: miId)
            .filter { $0.fecha > ahora }
            .sorted { $0.fecha < $1.fecha }
            .prefix(maximo)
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
            if let abrir = aviso.abrir { contenido.userInfo = ["abrir": abrir] }
            let partes = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: aviso.fecha)
            let disparador = UNCalendarNotificationTrigger(dateMatching: partes, repeats: false)
            let peticion = UNNotificationRequest(identifier: prefijo + aviso.id, content: contenido, trigger: disparador)
            try? await centro.add(peticion)
        }
    }

    /// Todos los avisos que tocan con los datos actuales (sin filtrar los ya pasados).
    func construirAvisos(almacen: Almacen, miId: String) -> [Aviso] {
        var avisos: [Aviso] = []
        let cal = Calendar.current
        func a(_ dia: Date, hora: Int, minuto: Int = 0) -> Date {
            cal.date(bySettingHour: hora, minute: minuto, second: 0, of: dia) ?? dia
        }

        let futuras = almacen.escapadas.filter { !$0.yaVivida }

        for e in futuras {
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

            // Lo que sigue destapa el destino: nunca para una sorpresa oculta.
            if oculta { continue }

            if activo(ClaveAviso.reservas) {
                for v in almacen.vuelosDe(e.id) {
                    let detalle = [v.aerolinea, v.numeroVuelo, v.terminalPuerta].filter { !$0.isEmpty }.joined(separator: " · ")
                    avisos.append(Aviso(
                        id: "vuelo-\(v.id)",
                        fecha: v.fechaHoraSalida.addingTimeInterval(-3 * 3600),
                        titulo: "✈️ Vuelo \(v.origen) → \(v.destino) en 3 h",
                        cuerpo: "Sale a las \(v.horaSalidaLocal) (hora local).\(detalle.isEmpty ? "" : " \(detalle)")"
                    ))
                }
                for t in almacen.trenesDe(e.id) {
                    avisos.append(Aviso(
                        id: "tren-\(t.id)",
                        fecha: t.fechaHoraSalida.addingTimeInterval(-2 * 3600),
                        titulo: "🚂 Tren a \(t.estacionDestino) en 2 h",
                        cuerpo: "Sale de \(t.estacionOrigen) a las \(t.fechaHoraSalida.formatted(date: .omitted, time: .shortened)) (\(t.operadora))."
                    ))
                }
                for h in almacen.alojamientosDe(e.id) {
                    let nombreAloj = h.nombre.isEmpty ? "el alojamiento" : h.nombre
                    avisos.append(Aviso(
                        id: "checkin-\(h.id)",
                        fecha: h.entrada.addingTimeInterval(-3600),
                        titulo: "🔑 Check-in en 1 h",
                        cuerpo: "Entrada en \(nombreAloj) a las \(h.entrada.formatted(date: .omitted, time: .shortened))."
                    ))
                    avisos.append(Aviso(
                        id: "checkout-\(h.id)",
                        fecha: h.salida.addingTimeInterval(-2 * 3600),
                        titulo: "🧳 Check-out en 2 h",
                        cuerpo: "Hay que dejar \(nombreAloj) a las \(h.salida.formatted(date: .omitted, time: .shortened))."
                    ))
                }
                // Entradas y tours con hora (museos, free tours…): 1 h antes.
                for en in almacen.entradasDe(e.id) where en.conFecha && en.conHora {
                    let hora = en.fecha.formatted(date: .omitted, time: .shortened)
                    let donde = en.direccion.isEmpty ? "" : " · \(en.direccion)"
                    avisos.append(Aviso(
                        id: "ticket-\(en.id)",
                        fecha: en.fecha.addingTimeInterval(-3600),
                        titulo: "\(en.tipoEntrada.emoji) \(en.nombreVisible) en 1 h",
                        cuerpo: "\(en.tipoEntrada.esTour ? "Quedada" : "Entrada") a las \(hora)\(donde)."
                    ))
                }
                // Coche de alquiler (CocheAlquiler.swift): recogerlo (1 h antes) y devolverlo (2 h antes).
                for c in almacen.cochesDe(e.id) {
                    let horaR = c.recogida.formatted(date: .omitted, time: .shortened)
                    let horaD = c.devolucion.formatted(date: .omitted, time: .shortened)
                    let dondeR = c.lugarRecogida.isEmpty ? "" : " en \(c.lugarRecogida)"
                    let dondeD = c.sitioDevolucion.isEmpty ? "" : " en \(c.sitioDevolucion)"
                    avisos.append(Aviso(
                        id: "cocheR-\(c.id)",
                        fecha: c.recogida.addingTimeInterval(-3600),
                        titulo: "🚗 Recoger el coche en 1 h",
                        cuerpo: "\(c.nombreVisible) a las \(horaR)\(dondeR). Al recogerlo, haced fotos del coche desde la app."
                    ))
                    avisos.append(Aviso(
                        id: "cocheD-\(c.id)",
                        fecha: c.devolucion.addingTimeInterval(-2 * 3600),
                        titulo: "🔑 Devolver el coche en 2 h",
                        cuerpo: "A las \(horaD)\(dondeD).\(c.politica == .lleno ? " Antes, llenad el depósito." : "") Haced fotos al dejarlo."
                    ))
                }
            }

            // Regalos y encargos (Regalos.swift): el penúltimo día a las 18:00 (o el único día
            // a las 10:00), si queda alguno sin comprar.
            if activo(ClaveAviso.regalos) {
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
                            cuerpo: "A las \(hora.formatted(date: .omitted, time: .shortened))."
                        ))
                    }
                }
            }
        }

        // Planes de un día (teatro, cine…): la víspera a las 20:00 y, el mismo día,
        // 1 h antes si tiene hora o a las 9:00 si no.
        if activo(ClaveAviso.planesDia) {
            for p in almacen.planes where !p.yaPasado {
                for aviso in Self.avisosPlan(p) {
                    avisos.append(Aviso(id: aviso.id, fecha: aviso.fecha, titulo: aviso.titulo, cuerpo: aviso.cuerpo))
                }
            }
        }

        // El anuario: el 31 de diciembre a las 19:00, si ese año ha habido alguna escapada.
        if activo(ClaveAviso.anuario) {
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
        let abrir = response.notification.request.content.userInfo["abrir"] as? String
        if abrir == "anuario" {
            Task { @MainActor in Avisos.compartido.abrirAnuario = true }
        }
        completionHandler()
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
            h.combine(e.esSorpresa); h.combine(e.diasRevelarAntes)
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
        }
        h.combine(checklist.filter { !$0.completado }.count)
        // Cada día nuevo se reprograman (y, al cambiar de año, entra el anuario del año nuevo).
        h.combine(dia)
        for r in regalos { h.combine("r"); h.combine(r.id); h.combine(r.comprado); h.combine(r.paraQuien) }
        for c in coches {
            h.combine("c"); h.combine(c.id); h.combine(c.recogida); h.combine(c.devolucion)
            h.combine(c.combustible); h.combine(c.lugarRecogida); h.combine(c.empresa)
        }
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
