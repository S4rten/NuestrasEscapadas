import SwiftUI

// ============================================================================
// GASTOS EN UN GRUPO DE AMIGOS
//  · Cada gasto se reparte a partes iguales entre las personas que elijáis
//    (`Gasto.repartoEntre`). Los gastos sin esa lista (los de antes, o los precios
//    de las reservas) se reparten entre todos los miembros, salvo los que eran
//    «solo de quien paga» (100 %) o «todo de la otra persona» (0 %).
//  · Saldo de cada uno = lo que ha pagado − lo que le toca + los pagos que ha hecho
//    − los que ha recibido. Positivo: le deben; negativo: debe.
//  · Para quedar en paz se proponen los pagos justos: el que más debe paga al que
//    más le deben, y así hasta acabar (como mucho, personas − 1 pagos).
//  · Los espacios de pareja no usan nada de esto: siguen como siempre.
// ============================================================================

/// Un pago que deja (en parte) las cuentas en paz: `de` le paga `importe` a `a`.
struct Transferencia: Identifiable, Equatable {
    let de: String
    let a: String
    let importe: Double
    var id: String { "\(de)>\(a)" }
}

enum CuentasGrupo {
    /// Entre quiénes se reparte un gasto.
    nonisolated static func participantes(_ g: Gasto, todos: [String]) -> [String] {
        if !g.repartoEntre.isEmpty { return g.repartoEntre }
        // Gastos sin lista (de antes de ser grupo, o de reservas).
        switch g.porcentajePagador {
        case 100: return [g.pagadoPorId]
        case 0:
            let otros = todos.filter { $0 != g.pagadoPorId }
            return otros.isEmpty ? [g.pagadoPorId] : otros
        default: return todos.isEmpty ? [g.pagadoPorId] : todos
        }
    }

    /// Lo que le toca pagar a cada persona según el reparto de cada gasto.
    nonisolated static func partes(gastos: [Gasto], personas: [String]) -> [String: Double] {
        var partes: [String: Double] = [:]
        for g in gastos {
            let p = participantes(g, todos: personas)
            guard !p.isEmpty else { continue }
            let cada = g.importe / Double(p.count)
            for id in p { partes[id, default: 0] += cada }
        }
        return partes
    }

    /// Lo que ha pagado cada persona.
    nonisolated static func pagado(gastos: [Gasto]) -> [String: Double] {
        var pagado: [String: Double] = [:]
        for g in gastos { pagado[g.pagadoPorId, default: 0] += g.importe }
        return pagado
    }

    /// Saldo de cada persona. Positivo: le deben esa cantidad; negativo: la debe.
    nonisolated static func saldos(gastos: [Gasto], pagos: [PagoPareja], personas: [String]) -> [String: Double] {
        var saldo: [String: Double] = [:]
        for id in personas { saldo[id] = 0 }
        for (id, importe) in pagado(gastos: gastos) { saldo[id, default: 0] += importe }
        for (id, importe) in partes(gastos: gastos, personas: personas) { saldo[id, default: 0] -= importe }
        for p in pagos {
            saldo[p.deId, default: 0] += p.importe
            saldo[p.aId, default: 0] -= p.importe
        }
        return saldo
    }

    /// Los pagos que dejan a todos en paz, con el mínimo de pagos razonable (el que más debe
    /// paga al que más le deben). Importes en céntimos; lo que no llega a 1 céntimo no cuenta.
    nonisolated static func transferencias(_ saldos: [String: Double]) -> [Transferencia] {
        // En céntimos enteros, para no arrastrar decimales.
        var deudores: [(id: String, cents: Int)] = []
        var acreedores: [(id: String, cents: Int)] = []
        for (id, s) in saldos {
            let cents = Int((s * 100).rounded())
            if cents < 0 { deudores.append((id, -cents)) } else if cents > 0 { acreedores.append((id, cents)) }
        }
        // Siempre en el mismo orden (por importe y, si empatan, por ID).
        deudores.sort { $0.cents != $1.cents ? $0.cents > $1.cents : $0.id < $1.id }
        acreedores.sort { $0.cents != $1.cents ? $0.cents > $1.cents : $0.id < $1.id }

        var resultado: [Transferencia] = []
        var i = 0
        var j = 0
        while i < deudores.count && j < acreedores.count {
            let cantidad = min(deudores[i].cents, acreedores[j].cents)
            if cantidad > 0 {
                resultado.append(Transferencia(de: deudores[i].id, a: acreedores[j].id, importe: Double(cantidad) / 100))
            }
            deudores[i].cents -= cantidad
            acreedores[j].cents -= cantidad
            if deudores[i].cents == 0 { i += 1 }
            if acreedores[j].cents == 0 { j += 1 }
        }
        return resultado
    }

    /// Todas las personas que salen en las cuentas: los miembros y cualquiera que aparezca
    /// en un gasto o un pago (alguien que ya no está en el espacio sigue contando).
    nonisolated static func personas(miembros: [String], gastos: [Gasto], pagos: [PagoPareja]) -> [String] {
        var lista = miembros
        func anadir(_ id: String) {
            if !id.isEmpty && !lista.contains(id) { lista.append(id) }
        }
        for g in gastos {
            anadir(g.pagadoPorId)
            g.repartoEntre.forEach(anadir)
        }
        for p in pagos {
            anadir(p.deId)
            anadir(p.aId)
        }
        return lista
    }
}

// MARK: - Resumen de la pestaña Gastos (grupo)

/// El total, lo de cada persona y los pagos para quedar en paz.
struct ResumenGastosGrupo: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion

    let escapada: Escapada
    let gastos: [Gasto]

    @State private var apuntando: Transferencia? = nil

    var body: some View {
        let pagos = almacen.pagosDe(escapada.id)
        let personas = CuentasGrupo.personas(miembros: almacen.miembros.map(\.id), gastos: gastos, pagos: pagos)
        let saldos = CuentasGrupo.saldos(gastos: gastos, pagos: pagos, personas: personas)
        let partes = CuentasGrupo.partes(gastos: gastos, personas: personas)
        let pagado = CuentasGrupo.pagado(gastos: gastos)
        let total = gastos.reduce(0) { $0 + $1.importe }

        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Antetitulo(texto: "Total del viaje")
                Text(total.formatoDivisa())
                    .font(.cifra(.largeTitle))
                    .foregroundStyle(Tema.tinta)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if total > 0 && !personas.isEmpty {
                    Text("Entre \(personas.count) personas")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Tema.coral)
                }
            }
            ForEach(personas, id: \.self) { id in
                filaPersona(id, pagado: pagado[id] ?? 0, parte: partes[id] ?? 0, saldo: saldos[id] ?? 0)
            }
        }
        .padding(.vertical, 6)

        ForEach(CuentasGrupo.transferencias(saldos)) { t in
            filaTransferencia(t)
        }
        .confirmationDialog("¿Apuntar este pago?", isPresented: Binding(
            get: { apuntando != nil },
            set: { if !$0 { apuntando = nil } }
        ), titleVisibility: .visible) {
            Button("Sí, ya está pagado") {
                if let t = apuntando { apuntar(t) }
                apuntando = nil
            }
            Button("Cancelar", role: .cancel) { apuntando = nil }
        } message: {
            if let t = apuntando {
                Text("Se apuntará que \(nombre(t.de)) le ha pagado \(t.importe.formatoDivisa()) a \(nombre(t.a)). No cuenta como gasto del viaje.")
            }
        }
    }

    private func nombre(_ id: String) -> String {
        id == sesion.miId ? sesion.miNombre : almacen.nombre(de: id, miId: sesion.miId)
    }

    /// «Ana · ha pagado 120 € · le tocan 80 €» y su saldo en una píldora.
    private func filaPersona(_ id: String, pagado: Double, parte: Double, saldo: Double) -> some View {
        let enPaz = abs(saldo) < 0.01
        let textoSaldo: String = enPaz ? "En paz" : (saldo > 0 ? "Le deben \(saldo.formatoDivisa())" : "Debe \((-saldo).formatoDivisa())")
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(id == sesion.miId ? "\(nombre(id)) (tú)" : nombre(id))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Tema.tinta)
                Text("Ha pagado \(pagado.formatoDivisa()) · Le toca \(parte.formatoDivisa())")
                    .font(.caption2)
                    .foregroundStyle(Tema.tintaSuave)
            }
            Spacer(minLength: 6)
            Text(textoSaldo)
                .font(.caption.bold())
                .foregroundStyle(enPaz || saldo > 0 ? Tema.salvia : Tema.coral)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background((enPaz || saldo > 0 ? Tema.salvia.opacity(0.12) : Tema.coralSuave), in: Capsule())
        }
        .padding(10)
        .background(Tema.caja, in: RoundedRectangle(cornerRadius: Tema.radioCaja, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// «Luis → Ana · 23,40 €» con el botón para apuntarlo.
    private func filaTransferencia(_ t: Transferencia) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.right.circle.fill")
                .foregroundStyle(Tema.coral)
            Text("\(nombre(t.de)) → \(nombre(t.a))")
                .font(.subheadline)
                .foregroundStyle(Tema.tinta)
            Spacer()
            Text(t.importe.formatoDivisa())
                .font(.cifra(.subheadline))
                .foregroundStyle(Tema.tinta)
            Button("Pagado") { apuntando = t }
                .buttonStyle(.bordered)
                .font(.caption.bold())
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Apuntar como pagado") { apuntando = t }
    }

    private func apuntar(_ t: Transferencia) {
        var pago = PagoPareja()
        pago.escapadaId = escapada.id
        pago.deId = t.de
        pago.aId = t.a
        pago.importe = t.importe
        pago.fecha = Date()
        almacen.guardar(pago, en: .pagos)
    }
}

// MARK: - Formulario de gasto (grupo): entre quiénes

/// Lista de personas con un interruptor cada una (por defecto, todas).
struct SelectorRepartoGrupo: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion

    @Binding var seleccion: Set<String>
    let importe: Double

    private var personas: [Miembro] {
        var lista = almacen.miembros
        // Alguien que ya no está en el espacio pero estaba en este gasto.
        for id in seleccion.sorted() where !lista.contains(where: { $0.id == id }) {
            lista.append(Miembro(id: id, nombre: almacen.nombre(de: id, miId: sesion.miId)))
        }
        return lista
    }

    var body: some View {
        Section {
            ForEach(personas) { m in
                Toggle(isOn: Binding(
                    get: { seleccion.contains(m.id) },
                    set: { dentro in
                        if dentro { seleccion.insert(m.id) } else { seleccion.remove(m.id) }
                    }
                )) {
                    Text(m.id == sesion.miId ? "\(m.nombre) (tú)" : m.nombre)
                }
            }
            HStack {
                Button("Todos") { seleccion = Set(personas.map(\.id)) }
                    .buttonStyle(.borderless)
                Spacer()
                Button("Solo yo") { seleccion = [sesion.miId] }
                    .buttonStyle(.borderless)
            }
            .font(.subheadline)
        } header: {
            Text("Entre quiénes")
        } footer: {
            Text(textoPie)
        }
    }

    private var textoPie: String {
        guard !seleccion.isEmpty else { return "Elige al menos una persona." }
        guard importe > 0 else { return "Se reparte a partes iguales entre las personas marcadas." }
        let cada = importe / Double(seleccion.count)
        return "A cada uno le tocan \(cada.formatoDivisa()) (\(seleccion.count) personas)."
    }
}
