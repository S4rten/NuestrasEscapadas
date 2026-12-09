import Foundation

// ============================================================================
// QUÉ SE VE EN CADA TIPO DE ESPACIO
// Es la ÚNICA lista: para quitar o volver a poner algo en un tipo de espacio se
// cambia aquí, y las pantallas preguntan con `almacen.capacidades.algo`.
// La web tiene la misma lista (con los mismos nombres): si se cambia aquí, también allí.
// Los textos («viaje» o «escapada») y quién manda (gestores) no van aquí.
// ============================================================================

struct CapacidadesEspacio: Equatable {
    var deseos = true               // pestaña Deseos
    var hucha = true                // hucha común en Próximas
    var sello = true                // «¡Sello conseguido!» al terminar un viaje
    var pasaporteYAnuario = true    // Ya vivido: pasaporte y anuario (y el aviso del anuario)
    var retosYRecuerdo = true       // pestañas Retos y Recuerdo de la ficha
    var regalos = true              // regalos y encargos para la familia (y su aviso)
    var revista = true              // la revista del viaje
    var sorpresas = true            // planes sorpresa (escapadas y planes de un día)
    var yAhoraQue = true            // «¿Y ahora qué?» cerca de donde estáis
    var opciones = true             // pestaña Opciones
    var ideas = true                // «Notas rápidas e ideas» en la Lista
    var entradas = true             // Reservas › Entradas y tours
    var paradas = true              // paradas por el camino en coche
    var presupuesto = true          // presupuesto del viaje y su reparto por categorías
    var gastosPorDia = true         // «Gastado por días» y los gastos del día en el Plan
    var planesDeUnDia = true        // planes de un día (teatro, cine…) en Próximas
    var agendaReuniones = false     // el Plan es una agenda de reuniones (formulario propio)
    var visados = false             // visados de los viajeros

    static func de(_ tipo: TipoEspacio) -> CapacidadesEspacio {
        switch tipo {
        case .pareja, .grupo:
            return CapacidadesEspacio()
        case .empresa:
            var c = CapacidadesEspacio()
            c.deseos = false
            c.hucha = false
            c.sello = false
            c.pasaporteYAnuario = false
            c.retosYRecuerdo = false
            c.regalos = false
            c.revista = false
            c.sorpresas = false
            c.yAhoraQue = false
            c.opciones = false
            c.ideas = false
            c.entradas = false
            c.paradas = false
            c.presupuesto = false
            c.gastosPorDia = false
            c.planesDeUnDia = false
            c.agendaReuniones = true
            c.visados = true
            return c
        }
    }
}

extension Almacen {
    /// Qué se ve en el espacio abierto (según su tipo).
    var capacidades: CapacidadesEspacio { .de(tipoEspacio) }
}
