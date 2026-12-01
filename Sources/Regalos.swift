import SwiftUI
import UIKit

// ============================================================================
// REGALOS Y ENCARGOS (pestaña Lista): a quién queréis traer algo y lo que os
// han pedido. Se marca al comprarlo; los encargos que os van a pagar recuerdan
// cuánto os deben hasta que os lo paguen. El penúltimo día del viaje avisa si
// queda algo por comprar (Avisos.swift), y «¿Y ahora qué?» propone tiendas de
// recuerdos cerca mientras falte alguno.
// ============================================================================

extension Almacen {
    func regalosDe(_ id: String) -> [Regalo] {
        regalos.filter { $0.escapadaId == id }.sorted { $0.creadoEn < $1.creadoEn }
    }

    /// Personas a las que soléis traer algo (de todos los viajes), las más repetidas primero.
    func personasDeRegalos() -> [String] {
        var cuenta: [String: (nombre: String, veces: Int)] = [:]
        for r in regalos {
            let nombre = r.paraQuien.recortado
            let clave = HorarioOSM.normalizar(nombre)
            guard !clave.isEmpty else { continue }
            let actual = cuenta[clave]
            cuenta[clave] = (nombre: actual?.nombre ?? nombre, veces: (actual?.veces ?? 0) + 1)
        }
        return cuenta.values
            .sorted { $0.veces != $1.veces ? $0.veces > $1.veces : $0.nombre < $1.nombre }
            .map { $0.nombre }
    }

    /// Las personas del último viaje anterior a este en el que apuntasteis regalos.
    func personasDelUltimoViaje(antesDe e: Escapada) -> [String] {
        let conRegalos = Set(regalos.map { $0.escapadaId })
        let anteriores = escapadas.filter { $0.id != e.id && conRegalos.contains($0.id) && $0.fechaInicio <= e.fechaInicio }
        guard let anterior = anteriores.max(by: { $0.fechaInicio < $1.fechaInicio }) else { return [] }
        return Regalos.personas(regalosDe(anterior.id))
    }
}

enum Regalos {
    /// Nombres de las personas de una lista de regalos, sin repetir y en orden.
    static func personas(_ lista: [Regalo]) -> [String] {
        var vistas: Set<String> = []
        var nombres: [String] = []
        for r in lista {
            let nombre = r.paraQuien.recortado
            let clave = HorarioOSM.normalizar(nombre)
            if !clave.isEmpty && !vistas.contains(clave) {
                vistas.insert(clave)
                nombres.append(nombre)
            }
        }
        return nombres
    }

    /// "Mamá, Laura y Pepe" (como mucho 4 nombres).
    static func textoPersonas(_ lista: [Regalo]) -> String {
        let nombres = personas(lista)
        if nombres.count > 4 { return nombres.prefix(4).joined(separator: ", ") + "…" }
        if nombres.count <= 1 { return nombres.first ?? "" }
        return nombres.dropLast().joined(separator: ", ") + " y " + (nombres.last ?? "")
    }

    /// Texto de un importe para escribirlo en un campo ("8" o "8,50").
    static func textoImporte(_ valor: Double) -> String {
        guard valor > 0 else { return "" }
        if valor == valor.rounded() { return "\(Int(valor))" }
        return String(format: "%.2f", valor).replacingOccurrences(of: ".", with: ",")
    }

    static func numero(_ texto: String) -> Double {
        max(0, Double(texto.recortado.replacingOccurrences(of: ",", with: ".")) ?? 0)
    }
}

// ============================================================================
// SECCIÓN EN LA PESTAÑA LISTA
// ============================================================================

struct SeccionRegalos: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    let escapada: Escapada
    @Binding var hoja: HojaDetalle?

    var body: some View {
        let lista = almacen.regalosDe(escapada.id)
        // Primero lo que falta por comprar, agrupado por persona.
        let ordenados = lista.sorted { a, b in
            if a.comprado != b.comprado { return !a.comprado }
            let pa = HorarioOSM.normalizar(a.paraQuien)
            let pb = HorarioOSM.normalizar(b.paraQuien)
            if pa != pb { return pa < pb }
            return a.creadoEn < b.creadoEn
        }
        let comprados = lista.filter { $0.comprado }.count

        Section {
            // «💡 Típico de Lisboa: azulejos, conservas…» (RegalosTipicos.swift).
            FilaRegalosTipicos(escapada: escapada, hoja: $hoja)
            if lista.isEmpty {
                Text("Apuntad a quién queréis traer algo y los encargos que os hagan (y si os los van a pagar).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                let anteriores = almacen.personasDelUltimoViaje(antesDe: escapada)
                if !anteriores.isEmpty {
                    Button {
                        copiar(anteriores)
                    } label: {
                        Label("Los mismos que la última vez: \(anteriores.prefix(4).joined(separator: ", "))\(anteriores.count > 4 ? "…" : "")",
                              systemImage: "arrow.triangle.2.circlepath")
                            .font(.subheadline)
                    }
                }
            } else {
                resumen(lista)
                ForEach(ordenados) { r in
                    fila(r)
                }
            }
            Button {
                hoja = .regalo(nil)
            } label: {
                Label("Añadir regalo o encargo", systemImage: "gift.fill")
            }
        } header: {
            HStack {
                Text("🎁 Regalos y encargos")
                Spacer()
                if !lista.isEmpty {
                    Text("\(comprados)/\(lista.count)")
                        .font(.caption.bold())
                }
            }
        } footer: {
            if !lista.isEmpty {
                Text("Toca un regalo para editarlo y el círculo para marcarlo como comprado. El penúltimo día del viaje os avisa si queda alguno.")
            }
        }
    }

    // MARK: Resumen

    @ViewBuilder
    private func resumen(_ lista: [Regalo]) -> some View {
        // Lo vuestro (los encargos que os pagan no cuentan como gasto vuestro).
        let propios = lista.filter { !($0.esEncargo && $0.loPagan) }
        let gastado: Double = propios.filter { $0.comprado }.reduce(0.0) { $0 + $1.precio }
        let previsto: Double = propios.reduce(0.0) { $0 + $1.presupuesto }
        let deben = lista.filter { $0.pendienteDeCobro }
        let debenTotal: Double = deben.reduce(0.0) { $0 + $1.precio }
        let faltan = lista.filter { !$0.comprado }

        VStack(alignment: .leading, spacing: 4) {
            if faltan.isEmpty {
                Text("✅ ¡Todo comprado!")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)
            } else {
                Text("🛍️ Faltan \(faltan.count) de \(lista.count): \(Regalos.textoPersonas(faltan))")
                    .font(.subheadline.weight(.semibold))
            }
            if gastado > 0 || previsto > 0 {
                Text(previsto > 0
                     ? "Gastado en regalos: \(gastado.formatoDivisa()) de \(previsto.formatoDivisa()) previstos"
                     : "Gastado en regalos: \(gastado.formatoDivisa())")
                    .font(.caption)
                    .foregroundStyle(previsto > 0 && gastado > previsto ? Color.red : Color.secondary)
            }
            if debenTotal > 0 {
                Text("💶 Os deben \(debenTotal.formatoDivisa()) de encargos: \(Regalos.textoPersonas(deben))")
                    .font(.caption.bold())
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: Fila

    private func fila(_ r: Regalo) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                alternar(r)
            } label: {
                Image(systemName: r.comprado ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(r.comprado ? Color.green : Color.secondary)
            }
            .buttonStyle(.borderless)

            VStack(alignment: .leading, spacing: 3) {
                Text(r.que.recortado.isEmpty ? "Algo para \(r.paraQuien)" : r.que)
                    .font(.subheadline.weight(.medium))
                    .strikethrough(r.comprado)
                    .foregroundStyle(r.comprado ? Color.secondary : Color.primary)
                Text(detalle(r))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                if r.pendienteDeCobro {
                    if r.precio > 0 {
                        Button {
                            almacen.actualizar(r.id, en: .regalos, campos: ["pagado": true])
                        } label: {
                            Label("Ya nos ha pagado \(r.precio.formatoDivisa())", systemImage: "eurosign.circle")
                                .font(.caption2.bold())
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(.orange)
                    } else {
                        Text("Apuntad el precio para saber cuánto os debe")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
            }

            Spacer(minLength: 0)

            if r.comprado && r.precio > 0 {
                Text(r.precio.formatoDivisa())
                    .font(.subheadline.monospacedDigit())
            } else if !r.comprado && r.presupuesto > 0 {
                Text("≤ \(r.presupuesto.formatoDivisa())")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        // La ventana va en la ficha entera (VistaDetalle): así se abre aunque la fila se mueva.
        .onTapGesture { hoja = .regalo(r) }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                almacen.borrar(id: r.id, de: .regalos)
            } label: {
                Label("Borrar", systemImage: "trash")
            }
        }
    }

    private func detalle(_ r: Regalo) -> String {
        var partes = ["Para \(r.paraQuien)"]
        if r.esEncargo {
            if r.loPagan {
                partes.append(r.pagado ? "📦 encargo · ya pagado" : "📦 encargo · os lo paga")
            } else {
                partes.append("📦 encargo")
            }
        }
        if r.comprado && !r.compradoPorId.isEmpty {
            partes.append("lo compró \(almacen.nombre(de: r.compradoPorId, miId: sesion.miId))")
        }
        let nota = r.notas.recortado
        if !nota.isEmpty { partes.append(nota) }
        return partes.joined(separator: " · ")
    }

    // MARK: Acciones

    private func alternar(_ r: Regalo) {
        let comprado = !r.comprado
        var campos: [String: Any] = ["comprado": comprado, "compradoPorId": comprado ? sesion.miId : ""]
        if !comprado { campos["pagado"] = false }
        almacen.actualizar(r.id, en: .regalos, campos: campos)
        if comprado {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            let que = r.que.recortado.isEmpty ? "el regalo" : r.que.recortado
            almacen.anotarNovedad(icono: "🎁", texto: "compró \(que) para \(r.paraQuien)", escapadaId: r.escapadaId)
        }
    }

    /// Apunta a las mismas personas que en el último viaje (sin decidir aún qué regalo).
    private func copiar(_ personas: [String]) {
        let ahora = Date()
        for (i, p) in personas.enumerated() {
            var r = Regalo()
            r.escapadaId = escapada.id
            r.paraQuien = p
            r.creadoPorId = sesion.miId
            r.creadoEn = ahora.addingTimeInterval(Double(i) * 0.01)     // mismo orden que la última vez
            almacen.guardar(r, en: .regalos, anotar: false)
        }
        almacen.anotarNovedad(icono: "🎁", texto: "apuntó regalos para \(personas.count) personas", escapadaId: escapada.id)
    }
}

// ============================================================================
// FORMULARIO: nuevo regalo o edición
// ============================================================================

struct FormularioRegalo: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var dismiss

    let escapada: Escapada
    let existente: Regalo?

    @State private var paraQuien: String
    @State private var que: String
    @State private var esEncargo: Bool
    @State private var loPagan: Bool
    @State private var pagado: Bool
    @State private var presupuestoTexto: String
    @State private var comprado: Bool
    @State private var precioTexto: String
    @State private var notas: String
    @State private var confirmandoBorrado = false

    /// `queInicial`: un regalo nuevo con el «¿Qué?» ya puesto (los típicos del destino, RegalosTipicos.swift).
    init(escapada: Escapada, existente: Regalo?, queInicial: String = "") {
        self.escapada = escapada
        self.existente = existente
        let r = existente ?? Regalo()
        _paraQuien = State(initialValue: r.paraQuien)
        _que = State(initialValue: existente == nil && !queInicial.isEmpty ? queInicial : r.que)
        _esEncargo = State(initialValue: r.esEncargo)
        _loPagan = State(initialValue: r.loPagan)
        _pagado = State(initialValue: r.pagado)
        _presupuestoTexto = State(initialValue: Regalos.textoImporte(r.presupuesto))
        _comprado = State(initialValue: r.comprado)
        _precioTexto = State(initialValue: Regalos.textoImporte(r.precio))
        _notas = State(initialValue: r.notas)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("¿Para quién? (ej: Mamá)", text: $paraQuien)
                        .textInputAutocapitalization(.words)
                    // Las personas de otros viajes: un toque y listo.
                    let sugeridas = almacen.personasDeRegalos()
                        .filter { HorarioOSM.normalizar($0) != HorarioOSM.normalizar(paraQuien) }
                    if !sugeridas.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Array(sugeridas.prefix(10)), id: \.self) { p in
                                    Button(p) { paraQuien = p }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                }
                            }
                        }
                    }
                    TextField("¿Qué? (opcional: imán, turrón, una camiseta…)", text: $que)
                } header: {
                    Text("Regalo")
                }

                Section {
                    Toggle("📦 Es un encargo (os lo han pedido)", isOn: $esEncargo)
                    if esEncargo {
                        Toggle("Os lo va a pagar", isOn: $loPagan)
                        if loPagan && comprado {
                            Toggle("Ya os lo ha pagado", isOn: $pagado)
                        }
                    }
                } footer: {
                    if esEncargo && loPagan {
                        Text("La lista os recuerda cuánto os debe hasta que marquéis que ya os lo ha pagado.")
                    }
                }

                Section {
                    TextField("Presupuesto en € (opcional)", text: $presupuestoTexto)
                        .keyboardType(.decimalPad)
                    Toggle("Ya está comprado", isOn: $comprado)
                    if comprado {
                        TextField("Precio en €", text: $precioTexto)
                            .keyboardType(.decimalPad)
                    }
                } header: {
                    Text("Dinero")
                }

                Section("Notas") {
                    TextField("Talla, color, dónde comprarlo…", text: $notas, axis: .vertical)
                        .lineLimit(2...5)
                }

                if existente != nil {
                    Section {
                        Button(role: .destructive) {
                            confirmandoBorrado = true
                        } label: {
                            Label("Borrar", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(existente == nil ? "Nuevo regalo" : (esEncargo ? "Encargo" : "Regalo"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { guardar() }
                        .disabled(paraQuien.recortado.isEmpty)
                }
            }
            .confirmationDialog("¿Borrar este regalo?", isPresented: $confirmandoBorrado, titleVisibility: .visible) {
                Button("Borrar", role: .destructive) {
                    if let r = existente { almacen.borrar(id: r.id, de: .regalos) }
                    dismiss()
                }
                Button("Cancelar", role: .cancel) {}
            }
        }
    }

    private func guardar() {
        var r = existente ?? Regalo()
        if existente == nil {
            r.escapadaId = escapada.id
            r.creadoPorId = sesion.miId
            r.creadoEn = Date()
        }
        r.paraQuien = paraQuien.recortado
        r.que = que.recortado
        r.esEncargo = esEncargo
        r.loPagan = esEncargo && loPagan
        r.presupuesto = Regalos.numero(presupuestoTexto)
        if comprado {
            if !r.comprado { r.compradoPorId = sesion.miId }
            r.precio = Regalos.numero(precioTexto)
            r.pagado = r.loPagan && pagado
        } else {
            r.compradoPorId = ""
            r.precio = 0
            r.pagado = false
        }
        r.comprado = comprado
        r.notas = notas.recortado
        almacen.guardar(r, en: .regalos)
        dismiss()
    }
}
