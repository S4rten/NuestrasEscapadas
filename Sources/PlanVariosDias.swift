import SwiftUI

// ============================================================================
// PLANES DE VARIOS DÍAS ("3 días en Mérida")
// El mismo plan se puede poner en varios días a la vez: se guarda una copia en
// cada día, como «todo el día», y todas llevan el mismo `grupoDias`. Así cada
// día tiene su plan (se marca como hecho por separado, se le puede poner hora…)
// y la app sabe que son el mismo: en qué días está, borrarlo de todos, etc.
// ============================================================================

enum PlanVariosDias {
    /// Todas las copias del mismo plan (él incluido), ordenadas por día.
    @MainActor
    static func copias(de a: Actividad, almacen: Almacen) -> [Actividad] {
        guard !a.grupoDias.isEmpty else { return [a] }
        let lista = almacen.actividades.filter { $0.escapadaId == a.escapadaId && $0.grupoDias == a.grupoDias }
        return lista.isEmpty ? [a] : lista.sorted { $0.dia < $1.dia }
    }

    /// "Días 3 a 5" o "Días 2, 4 y 5". nil si es un solo día.
    static func textoDias(_ dias: [Int]) -> String? {
        let lista = Array(Set(dias)).sorted()
        guard lista.count > 1, let primero = lista.first, let ultimo = lista.last else { return nil }
        if ultimo - primero + 1 == lista.count {
            return "Días \(primero) a \(ultimo)"
        }
        let anteriores = lista.dropLast().map { String($0) }.joined(separator: ", ")
        return "Días \(anteriores) y \(ultimo)"
    }

    /// Un solo plan por grupo (el del primer día): al valorar el viaje, "Mérida" sale una vez.
    static func sinRepetir(_ planes: [Actividad]) -> [Actividad] {
        var vistos = Set<String>()
        var resultado: [Actividad] = []
        for a in planes.sorted(by: { $0.dia < $1.dia }) {
            if a.grupoDias.isEmpty {
                resultado.append(a)
            } else if !vistos.contains(a.grupoDias) {
                vistos.insert(a.grupoDias)
                resultado.append(a)
            }
        }
        return resultado
    }

    /// Copia del plan para otro día: como «todo el día» y sin lo que es de cada día
    /// (hecho, hora, estrellas).
    static func copia(de a: Actividad, dia: Int, grupo: String) -> Actividad {
        var nueva = a
        nueva.id = nuevoId()
        nueva.dia = dia
        nueva.todoElDia = true
        nueva.hora = nil
        nueva.completada = false
        nueva.estrellas = 0
        nueva.repetiriamos = false
        nueva.grupoDias = grupo
        nueva.creadaEn = Date()
        return nueva
    }

    /// Guarda un plan nuevo en varios días a la vez (en cada uno, como «todo el día»).
    @MainActor
    static func guardar(_ plan: Actividad, enDias dias: [Int], almacen: Almacen) {
        let lista = Array(Set(dias)).sorted()
        guard let primero = lista.first else { return }
        if lista.count == 1 {
            almacen.guardar(copia(de: plan, dia: primero, grupo: ""), en: .actividades)
            return
        }
        let grupo = nuevoId()
        for d in lista {
            almacen.guardar(copia(de: plan, dia: d, grupo: grupo), en: .actividades, anotar: false)
        }
        // Una sola novedad para todo el plan (no una por día).
        almacen.anotarNovedad(icono: "🌞", texto: "añadió un plan de \(lista.count) días: \(plan.nombreSitio)", escapadaId: plan.escapadaId)
    }

    /// Borra el plan de todos sus días.
    @MainActor
    static func borrarTodos(_ a: Actividad, almacen: Almacen) {
        let ids = copias(de: a, almacen: almacen).map(\.id)
        almacen.borrarConDeshacer(ids, de: .actividades, texto: "Plan borrado de los \(ids.count) días")
    }
}

/// Días del viaje para marcar varios a la vez (5 por fila).
struct SelectorVariosDias: View {
    let escapada: Escapada
    @Binding var seleccion: Set<Int>
    /// Día que siempre va marcado y no se puede quitar (el del propio plan, al editarlo).
    var diaFijo: Int? = nil

    // "static": así no cuenta como propiedad del inicializador de la vista.
    private static let columnas = 5

    private var filas: [[Int]] {
        let dias = Array(1...max(1, escapada.totalDias))
        let n = SelectorVariosDias.columnas
        return stride(from: 0, to: dias.count, by: n).map { inicio in
            Array(dias[inicio..<min(inicio + n, dias.count)])
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            ForEach(filas, id: \.self) { fila in
                HStack(spacing: 8) {
                    ForEach(fila, id: \.self) { d in
                        Button {
                            cambiar(d)
                        } label: {
                            etiqueta(d, marcado: seleccion.contains(d) || d == diaFijo)
                        }
                        .buttonStyle(.plain)
                        .disabled(d == diaFijo)
                    }
                    // Huecos invisibles al final: así todos los días miden lo mismo.
                    ForEach(fila.count..<SelectorVariosDias.columnas, id: \.self) { _ in
                        etiqueta(1, marcado: false)
                            .hidden()
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func cambiar(_ d: Int) {
        guard d != diaFijo else { return }
        if seleccion.contains(d) {
            seleccion.remove(d)
        } else {
            seleccion.insert(d)
        }
    }

    private func etiqueta(_ d: Int, marcado: Bool) -> some View {
        VStack(spacing: 2) {
            Text("Día \(d)")
                .font(.caption.bold())
            Text(escapada.fechaParaDia(d).formatted(.dateTime.day().month(.abbreviated)))
                .font(.caption2)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(marcado ? Tema.coral : Tema.caja)
        .foregroundStyle(marcado ? Color.white : Tema.tinta)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
