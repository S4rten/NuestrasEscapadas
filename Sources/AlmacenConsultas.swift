import Foundation
import FirebaseFirestore

// ============================================================================
// ALMACÉN: PERSONAS Y CONSULTAS POR ESCAPADA
// Parte de Almacen (Almacen.swift), separada solo para que se lea mejor:
// el código es el mismo que estaba allí.
// ============================================================================

extension Almacen {
    // MARK: Personas

    func nombre(de id: String, miId: String) -> String {
        // También para uno mismo: el nombre que sale en Miembros (en vez de "Tú").
        if id == miId { return miembros.first(where: { $0.id == id })?.nombre ?? "Tú" }
        return miembros.first(where: { $0.id == id })?.nombre ?? (esGrupo ? "Alguien" : "Tu pareja")
    }

    /// El nombre de la otra persona. En un grupo, los de los demás («Ana, Luis y Marta»).
    func nombreDePareja(miId: String) -> String {
        let otros = miembros.filter { $0.id != miId }.map(\.nombre)
        if esGrupo && otros.count > 1 { return Almacen.listaDeNombres(otros) }
        return otros.first ?? (esGrupo ? "Los demás" : "Tu pareja")
    }

    /// «Ana», «Ana y Luis», «Ana, Luis y Marta».
    nonisolated static func listaDeNombres(_ nombres: [String]) -> String {
        guard nombres.count > 1 else { return nombres.first ?? "" }
        return nombres.dropLast().joined(separator: ", ") + " y " + (nombres.last ?? "")
    }

    func hayPareja(miId: String) -> Bool {
        miembros.contains(where: { $0.id != miId })
    }

    // MARK: Consultas por escapada

    func escapada(_ id: String) -> Escapada? {
        escapadas.first(where: { $0.id == id })
    }

    /// La lista de una colección agrupada por escapada (u otra clave) y ya ordenada.
    /// Se calcula la primera vez que se pide tras cada cambio de la nube y luego se reutiliza.
    /// `lista` se lee siempre (también si ya estaba agrupada): así cada pantalla se sigue
    /// redibujando cuando cambia esa colección.
    func agrupado<T>(_ coleccion: Coleccion, _ lista: [T], por clave: (T) -> String,
                     orden: (T, T) -> Bool) -> [String: [T]] {
        if let hecho = agrupados[coleccion] as? [String: [T]] { return hecho }
        let hecho = Almacen.agrupar(lista, por: clave, orden: orden)
        agrupados[coleccion] = hecho
        return hecho
    }

    /// Lo mismo que `filter` + `sorted` para cada clave, pero de una vez para todas.
    nonisolated static func agrupar<T>(_ lista: [T], por clave: (T) -> String,
                                       orden: (T, T) -> Bool) -> [String: [T]] {
        Dictionary(grouping: lista, by: clave).mapValues { $0.sorted(by: orden) }
    }

    func vuelosDe(_ id: String) -> [Vuelo] {
        agrupado(.vuelos, vuelos, por: { $0.escapadaId }, orden: { $0.fechaHoraSalida < $1.fechaHoraSalida })[id] ?? []
    }

    func trenesDe(_ id: String) -> [TrenViaje] {
        agrupado(.trenes, trenes, por: { $0.escapadaId }, orden: { $0.fechaHoraSalida < $1.fechaHoraSalida })[id] ?? []
    }

    func alojamientosDe(_ id: String) -> [Alojamiento] {
        agrupado(.alojamientos, alojamientos, por: { $0.escapadaId }, orden: { $0.entrada < $1.entrada })[id] ?? []
    }

    /// Entradas y tours: primero las que tienen día (por fecha y hora); al final, las de fecha abierta.
    func entradasDe(_ id: String) -> [Entrada] {
        agrupado(.entradas, entradas, por: { $0.escapadaId }, orden: { (a: Entrada, b: Entrada) -> Bool in
            if a.conFecha != b.conFecha { return a.conFecha }
            return a.conFecha ? a.fecha < b.fecha : a.creadoEn < b.creadoEn
        })[id] ?? []
    }

    func gastosDe(_ id: String) -> [Gasto] {
        agrupado(.gastos, gastos, por: { $0.escapadaId }, orden: { $0.fecha > $1.fecha })[id] ?? []
    }

    func checklistDe(_ id: String) -> [ItemChecklist] {
        agrupado(.checklist, checklist, por: { $0.escapadaId }, orden: { $0.creadoEn < $1.creadoEn })[id] ?? []
    }

    func actividadesDe(_ id: String) -> [Actividad] {
        agrupado(.actividades, actividades, por: { $0.escapadaId }, orden: { $0.creadaEn < $1.creadaEn })[id] ?? []
    }

    func ideasDe(_ id: String) -> [Idea] {
        agrupado(.ideas, ideas, por: { $0.escapadaId }, orden: { $0.creadaEn < $1.creadaEn })[id] ?? []
    }

    func retosDe(_ id: String) -> [Reto] {
        agrupado(.retos, retos, por: { $0.escapadaId }, orden: { $0.creadoEn < $1.creadoEn })[id] ?? []
    }

    func reto(_ id: String) -> Reto? {
        retos.first(where: { $0.id == id })
    }

    func pagosDe(_ id: String) -> [PagoPareja] {
        agrupado(.pagos, pagos, por: { $0.escapadaId }, orden: { $0.fecha > $1.fecha })[id] ?? []
    }

    func opcionesDe(_ id: String) -> [Opcion] {
        agrupado(.opciones, opciones, por: { $0.escapadaId }, orden: { $0.creadoEn < $1.creadoEn })[id] ?? []
    }

    func aportacionesDe(hucha id: String) -> [Aportacion] {
        agrupado(.aportaciones, aportaciones, por: { $0.huchaId }, orden: { $0.fecha > $1.fecha })[id] ?? []
    }

    func ahorrado(en hucha: Hucha) -> Double {
        aportaciones.filter { $0.huchaId == hucha.id }.reduce(0) { $0 + $1.importe }
    }

    /// Borra la hucha y todas sus aportaciones.
    func borrarHucha(_ hucha: Hucha) {
        guard !codigo.isEmpty else { return }
        let lote = Firestore.firestore().batch()
        for a in aportaciones where a.huchaId == hucha.id { lote.deleteDocument(referencia(.aportaciones, a.id)) }
        lote.deleteDocument(referencia(.huchas, hucha.id))
        lote.commit { [weak self] error in
            if let error = error {
                Task { @MainActor in self?.registrarFallo(error, "borrar la hucha") }
            }
        }
    }

    /// Marca una opción como la elegida de su tipo (y quita la marca a las demás de ese tipo).
    func elegirOpcion(_ opcion: Opcion, elegida: Bool) {
        guard !codigo.isEmpty else { return }
        let lote = Firestore.firestore().batch()
        if elegida {
            for o in opciones where o.escapadaId == opcion.escapadaId && o.tipo == opcion.tipo && o.id != opcion.id && o.elegida {
                lote.updateData(["elegida": false], forDocument: referencia(.opciones, o.id))
            }
            anotarNovedad(icono: "✅", texto: "eligió la opción \(opcion.titulo)", escapadaId: opcion.escapadaId)
        }
        lote.updateData(["elegida": elegida], forDocument: referencia(.opciones, opcion.id))
        lote.commit { [weak self] error in
            if let error = error {
                Task { @MainActor in self?.registrarFallo(error, "elegir la opción") }
            }
        }
    }

    /// Fechas especiales ordenadas por la próxima vez que tocan.
    var fechasEspecialesOrdenadas: [FechaEspecial] {
        fechasEspeciales.sorted { ($0.diasHasta() ?? Int.max) < ($1.diasHasta() ?? Int.max) }
    }

    func totalGastado(_ id: String) -> Double {
        gastosDe(id).reduce(0) { $0 + $1.importe }
    }

    /// Primera salida (vuelo o tren) del día de inicio, para la cuenta atrás.
    func primeraSalida(de escapada: Escapada) -> Date? {
        let inicio = escapada.fechaInicio.inicioDelDia
        let fin = inicio.sumando(dias: 1)
        let fechas = vuelosDe(escapada.id).map { $0.fechaHoraSalida } + trenesDe(escapada.id).map { $0.fechaHoraSalida }
        return fechas.filter { $0 >= inicio && $0 < fin }.min()
    }
}
