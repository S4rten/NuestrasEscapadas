import SwiftUI

// ============================================================================
// PRESUPUESTO POR CATEGORÍAS (pestaña Gastos)
// El presupuesto del viaje se puede repartir entre comida, transporte,
// alojamiento, entradas y otros. Cada categoría tiene su barra: lo gastado
// frente a lo previsto (salvia, ámbar al 80 %, rojo si os pasáis).
// Se guarda en `Escapada.presupuestoCategorias` y se puede cambiar con las
// mismas reglas que el presupuesto total (hasta el día antes de salir).
// ============================================================================

/// Una categoría con lo previsto y lo gastado.
struct FilaCategoria: Identifiable, Equatable {
    let categoria: CategoriaGasto
    let previsto: Double      // 0 = sin presupuesto para esta categoría
    let gastado: Double

    var id: String { categoria.rawValue }
    var tienePrevisto: Bool { previsto > 0 }
    var proporcion: Double { previsto > 0 ? gastado / previsto : 0 }
    var restante: Double { previsto - gastado }
    var pasado: Bool { previsto > 0 && gastado > previsto + 0.005 }
}

/// Cálculos del reparto (sin interfaz: se prueban en Tests/PruebasPresupuestoCategorias.swift).
enum RepartoPresupuesto {
    /// Categoría de un gasto; las desconocidas cuentan como «Otros» (igual que su icono).
    static func categoria(de gasto: Gasto) -> CategoriaGasto {
        CategoriaGasto(rawValue: gasto.categoria) ?? .otros
    }

    /// Las categorías con algo gastado o previsto, en el orden de siempre.
    static func filas(gastos: [Gasto], reparto: [String: Double]) -> [FilaCategoria] {
        CategoriaGasto.allCases.compactMap { cat in
            let gastado = gastos.filter { categoria(de: $0) == cat }.reduce(0) { $0 + $1.importe }
            let previsto = max(0, reparto[cat.rawValue] ?? 0)
            guard gastado > 0 || previsto > 0 else { return nil }
            return FilaCategoria(categoria: cat, previsto: previsto, gastado: gastado)
        }
    }

    /// Suma de lo repartido (solo categorías conocidas y cantidades positivas).
    static func repartido(_ reparto: [String: Double]) -> Double {
        CategoriaGasto.allCases.reduce(0) { $0 + max(0, reparto[$1.rawValue] ?? 0) }
    }

    /// Lo que queda del total sin asignar a ninguna categoría (negativo = repartido de más).
    static func sinRepartir(total: Double, reparto: [String: Double]) -> Double {
        total - repartido(reparto)
    }

    /// Lo que se guarda: categorías conocidas, cantidades mayores que 0 y redondeadas a céntimos.
    static func limpio(_ reparto: [String: Double]) -> [String: Double] {
        var resultado: [String: Double] = [:]
        for cat in CategoriaGasto.allCases {
            if let valor = reparto[cat.rawValue], valor > 0 {
                resultado[cat.rawValue] = (valor * 100).rounded() / 100
            }
        }
        return resultado
    }

    /// Texto escrito en el formulario → cantidad. "" = 0; "12,5" = 12.5; nil si no es válido.
    static func numero(_ texto: String) -> Double? {
        let t = texto.recortado.replacingOccurrences(of: ",", with: ".")
        if t.isEmpty { return 0 }
        guard let v = Double(t), v >= 0, v.isFinite else { return nil }
        return v
    }

    /// Cantidad → texto para el formulario ("" si es 0).
    static func texto(_ valor: Double) -> String {
        guard valor > 0 else { return "" }
        if valor == valor.rounded() { return String(format: "%.0f", valor) }
        return String(format: "%.2f", valor).replacingOccurrences(of: ".", with: ",")
    }
}

// ============================================================================
// SECCIÓN EN LA PESTAÑA GASTOS
// ============================================================================

struct SeccionPresupuestoCategorias: View {
    let escapada: Escapada
    let gastos: [Gasto]

    @State private var repartiendo = false

    var body: some View {
        let filas = RepartoPresupuesto.filas(gastos: gastos, reparto: escapada.presupuestoCategorias)
        let hayReparto = !RepartoPresupuesto.limpio(escapada.presupuestoCategorias).isEmpty
        let totalGastado = gastos.reduce(0) { $0 + $1.importe }

        if !filas.isEmpty || (escapada.presupuestoEditable && escapada.tienePresupuesto) {
            Section {
                ForEach(filas) { fila in
                    filaCategoria(fila, totalGastado: totalGastado)
                }

                if escapada.presupuestoEditable {
                    Button {
                        repartiendo = true
                    } label: {
                        Label(hayReparto ? "Cambiar el reparto" : "Repartir el presupuesto por categorías",
                              systemImage: "chart.bar.doc.horizontal")
                    }
                }
            } header: {
                CabeceraSeccion(titulo: "Por categorías")
            } footer: {
                pie(hayReparto: hayReparto)
            }
            .sheet(isPresented: $repartiendo) {
                RepartoPresupuestoView(escapada: escapada, gastos: gastos)
            }
        }
    }

    private func filaCategoria(_ fila: FilaCategoria, totalGastado: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(fila.categoria.icono)
                    .font(.title3)
                    .cajaEscalable(34, relativoA: .title3)
                    .background(Tema.caja, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(fila.categoria.rawValue)
                        .font(.titular(.subheadline))
                        .foregroundStyle(Tema.tinta)
                    if fila.tienePrevisto {
                        Text(fila.pasado
                             ? "Os habéis pasado \((-fila.restante).formatoDivisa())"
                             : "Quedan \(fila.restante.formatoDivisa())")
                            .font(.caption2.bold())
                            .foregroundStyle(color(fila))
                    } else {
                        Text("Sin presupuesto propio")
                            .font(.caption2)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(fila.gastado.formatoDivisa())
                        .font(.cifra(.subheadline))
                        .foregroundStyle(fila.pasado ? Color.red : Tema.tinta)
                    if fila.tienePrevisto {
                        Text("de \(fila.previsto.formatoDivisa())")
                            .font(.caption2)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                }
            }
            // Con presupuesto propio: lo gastado frente a lo previsto.
            // Sin él: qué parte del total se ha ido en esta categoría.
            if fila.tienePrevisto {
                BarraProgreso(valor: fila.proporcion, color: color(fila), alto: 6)
            } else if totalGastado > 0 {
                BarraProgreso(valor: fila.gastado / totalGastado, color: Tema.marino.opacity(0.55), alto: 4)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func color(_ fila: FilaCategoria) -> Color {
        if fila.pasado { return .red }
        if fila.proporcion > 0.8 { return Tema.ambar }
        return Tema.salvia
    }

    @ViewBuilder
    private func pie(hayReparto: Bool) -> some View {
        if hayReparto && escapada.tienePresupuesto {
            let sinRepartir = RepartoPresupuesto.sinRepartir(total: escapada.presupuesto, reparto: escapada.presupuestoCategorias)
            if sinRepartir > 0.005 {
                Text("\(sinRepartir.formatoDivisa()) del presupuesto sin asignar a ninguna categoría.")
            } else if sinRepartir < -0.005 {
                Text("⚠️ Lo repartido supera el presupuesto total en \((-sinRepartir).formatoDivisa()).")
            } else {
                Text("Todo el presupuesto está repartido.")
            }
        } else if !hayReparto {
            Text("Las barras azules muestran qué parte de lo gastado se va en cada categoría.")
        }
    }
}

// ============================================================================
// FORMULARIO: repartir el presupuesto
// ============================================================================

struct RepartoPresupuestoView: View {
    @Environment(Almacen.self) var almacen
    @Environment(\.dismiss) private var dismiss

    let escapada: Escapada
    let gastos: [Gasto]

    @State private var textos: [String: String] = [:]
    @State private var cargado = false

    private var valores: [String: Double?] {
        var r: [String: Double?] = [:]
        for cat in CategoriaGasto.allCases {
            r[cat.rawValue] = RepartoPresupuesto.numero(textos[cat.rawValue] ?? "")
        }
        return r
    }

    private var hayErrores: Bool { valores.values.contains { $0 == nil } }

    private var reparto: [String: Double] {
        var r: [String: Double] = [:]
        for (clave, valor) in valores { if let v = valor { r[clave] = v } }
        return r
    }

    var body: some View {
        let repartido = RepartoPresupuesto.repartido(reparto)

        NavigationStack {
            Form {
                Section {
                    ForEach(CategoriaGasto.allCases, id: \.rawValue) { cat in
                        let gastado = gastos.filter { RepartoPresupuesto.categoria(de: $0) == cat }.reduce(0) { $0 + $1.importe }
                        HStack(spacing: 10) {
                            Text(cat.icono)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(cat.rawValue)
                                    .foregroundStyle(Tema.tinta)
                                if gastado > 0 {
                                    Text("Gastado: \(gastado.formatoDivisa())")
                                        .font(.caption2)
                                        .foregroundStyle(Tema.tintaSuave)
                                }
                            }
                            Spacer(minLength: 8)
                            TextField("0", text: texto(cat))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 110)
                                .foregroundStyle(valores[cat.rawValue] == .some(nil) ? Color.red : Tema.tinta)
                            Text("€")
                                .foregroundStyle(Tema.tintaSuave)
                        }
                    }
                } header: {
                    Text("Cuánto para cada cosa")
                } footer: {
                    Text("Dejad en blanco las categorías sin límite propio. Los precios de las reservas cuentan en Transporte o Alojamiento.")
                }

                Section {
                    filaResumen("Repartido", repartido)
                    if escapada.tienePresupuesto {
                        filaResumen("Presupuesto total", escapada.presupuesto)
                        let queda = escapada.presupuesto - repartido
                        HStack {
                            Text(queda >= 0 ? "Sin asignar" : "Os pasáis del total")
                            Spacer()
                            Text(abs(queda).formatoDivisa())
                                .font(.cifra(.body))
                                .foregroundStyle(queda < -0.005 ? Color.red : Tema.tinta)
                        }
                        if queda > 0.005 {
                            Button("Poner lo que falta en «Otros»") {
                                let actual = RepartoPresupuesto.numero(textos[CategoriaGasto.otros.rawValue] ?? "") ?? 0
                                textos[CategoriaGasto.otros.rawValue] = RepartoPresupuesto.texto(actual + queda)
                            }
                            .disabled(hayErrores)
                        }
                    }
                    if hayErrores {
                        Text("Hay alguna cantidad que no es un número.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text("Resumen")
                } footer: {
                    if !escapada.tienePresupuesto {
                        Text("Este viaje no tiene presupuesto total: cada categoría tendrá su propio límite.")
                    }
                }

                if !RepartoPresupuesto.limpio(escapada.presupuestoCategorias).isEmpty {
                    Section {
                        Button("Quitar el reparto", role: .destructive) {
                            guardar([:])
                        }
                    }
                }
            }
            .fondoPapel()
            .navigationTitle("Repartir presupuesto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { guardar(reparto) }
                        .disabled(hayErrores)
                }
            }
            .onAppear {
                guard !cargado else { return }
                for cat in CategoriaGasto.allCases {
                    textos[cat.rawValue] = RepartoPresupuesto.texto(escapada.presupuestoCategorias[cat.rawValue] ?? 0)
                }
                cargado = true
            }
        }
    }

    private func texto(_ cat: CategoriaGasto) -> Binding<String> {
        Binding(
            get: { textos[cat.rawValue] ?? "" },
            set: { textos[cat.rawValue] = $0 }
        )
    }

    private func filaResumen(_ titulo: String, _ valor: Double) -> some View {
        HStack {
            Text(titulo)
            Spacer()
            Text(valor.formatoDivisa())
                .font(.cifra(.body))
                .foregroundStyle(Tema.tinta)
        }
    }

    private func guardar(_ nuevo: [String: Double]) {
        almacen.actualizar(escapada.id, en: .escapadas, campos: ["presupuestoCategorias": RepartoPresupuesto.limpio(nuevo)])
        dismiss()
    }
}
