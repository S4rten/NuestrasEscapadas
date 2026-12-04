import SwiftUI
import UIKit
import CoreText

// ============================================================================
// ITINERARIO DEL VIAJERO (empresa; menú ⋯ del viaje, en lugar del de la familia)
// Parte del itinerario para la familia y añade lo de cada viajero: su visado,
// la agenda con las reuniones (hora, contacto y notas), quién más viaja y
// quiénes son los gestores. Se manda como texto o como PDF (A4).
// Sin datos personales: ni pasaporte ni teléfonos que no hayáis escrito vosotros.
// ============================================================================

extension Almacen {
    /// Texto del itinerario de un viajero de un viaje de empresa.
    func itinerarioViajero(_ e: Escapada, persona: String) -> String {
        let quien = nombre(de: persona, miId: miIdActual)
        var lineas: [String] = ["Itinerario de \(quien)", ""]

        // Fechas, vuelos, trenes, alojamiento y emergencias: como el de la familia, sin el plan.
        lineas.append(itinerarioFamilia(e, conPlan: false))

        // La agenda de cada día, con las reuniones en detalle.
        var dias: [String] = []
        for d in 1...max(1, e.totalDias) {
            let planes = UbicadorPlanes.ordenadas(almacen: self, escapada: e, dia: d)
            guard !planes.isEmpty else { continue }
            var estilo = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
            estilo.timeZone = .current
            dias.append("")
            dias.append("Día \(d), \(e.fechaParaDia(d).formatted(estilo))")
            for a in planes {
                var linea = "• "
                if let h = a.hora, !a.todoElDia { linea += "\(h.formatted(date: .omitted, time: .shortened)) " }
                linea += a.esReunion ? "Reunión: \(a.nombreSitio)" : a.nombreSitio
                dias.append(linea)
                if !a.direccion.isEmpty { dias.append("   📍 \(a.direccion)") }
                if !a.contacto.isEmpty { dias.append("   👤 \(a.contacto)") }
                if !a.notas.isEmpty { dias.append("   📝 \(a.notas)") }
            }
        }
        if !dias.isEmpty {
            lineas.append("")
            lineas.append("🗓️ Agenda")
            lineas.append(contentsOf: dias)
        }

        // Su visado y el equipo.
        lineas.append("")
        lineas.append("🛂 Visado: \(visado(de: e, persona: persona).etiqueta)")
        let otros = viajerosDe(e).filter { $0 != persona }.map { nombre(de: $0, miId: miIdActual) }
        if !otros.isEmpty {
            lineas.append("👥 También viajan: \(Almacen.listaDeNombres(otros))")
        }
        let nombresGestores = accesos.filter { gestores.contains($0.id) }
            .map { nombre(de: $0.miId, miId: miIdActual) }
        var vistos: [String] = []
        for n in nombresGestores where !vistos.contains(n) { vistos.append(n) }
        if !vistos.isEmpty {
            lineas.append("🧭 Gestores de viajes: \(Almacen.listaDeNombres(vistos))")
        }
        return lineas.joined(separator: "\n")
    }
}

/// Crea un PDF A4 con un texto (la primera línea, de título). Lo deja en un archivo temporal.
enum PDFTexto {
    static func crear(texto: String, nombreArchivo: String) -> URL? {
        let pagina = CGRect(x: 0, y: 0, width: 595, height: 842)      // A4 en puntos
        let margen: CGFloat = 48

        let partes = texto.components(separatedBy: "\n")
        let titulo = partes.first ?? ""
        let cuerpo = partes.dropFirst().joined(separator: "\n")
        let parrafo = NSMutableParagraphStyle()
        parrafo.lineSpacing = 2
        parrafo.paragraphSpacing = 2
        let completo = NSMutableAttributedString(string: titulo + "\n", attributes: [
            .font: UIFont.systemFont(ofSize: 18, weight: .bold),
            .foregroundColor: UIColor.black,
            .paragraphStyle: parrafo
        ])
        completo.append(NSAttributedString(string: cuerpo, attributes: [
            .font: UIFont.systemFont(ofSize: 11),
            .foregroundColor: UIColor.black,
            .paragraphStyle: parrafo
        ]))

        let limpio = nombreArchivo.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined(separator: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(limpio.isEmpty ? "Itinerario" : limpio).pdf")
        let framesetter = CTFramesetterCreateWithAttributedString(completo as CFAttributedString)
        let renderer = UIGraphicsPDFRenderer(bounds: pagina)
        do {
            try renderer.writePDF(to: url) { contexto in
                var inicio = 0
                let total = completo.length
                repeat {
                    contexto.beginPage()
                    let cg = contexto.cgContext
                    cg.saveGState()
                    // CoreText dibuja con el origen abajo: se da la vuelta a la página.
                    cg.translateBy(x: 0, y: pagina.height)
                    cg.scaleBy(x: 1, y: -1)
                    let caja = pagina.insetBy(dx: margen, dy: margen)
                    let marco = CTFramesetterCreateFrame(framesetter, CFRange(location: inicio, length: 0),
                                                         CGPath(rect: caja, transform: nil), nil)
                    CTFrameDraw(marco, cg)
                    let cabe = CTFrameGetVisibleStringRange(marco).length
                    cg.restoreGState()
                    if cabe <= 0 { break }                          // por si algo no cupiera nunca
                    inicio += cabe
                } while inicio < total
            }
            return url
        } catch {
            return nil
        }
    }
}

/// Ventana para ver el itinerario de un viajero y mandarlo (texto o PDF).
struct ItinerarioViajeroView: View {
    @Environment(Almacen.self) var almacen
    @Environment(\.dismiss) private var dismiss
    let escapada: Escapada

    @State private var persona = ""
    @State private var pdf: URL? = nil
    @State private var copiado = false

    private var texto: String {
        almacen.itinerarioViajero(escapada, persona: persona)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Viajero", selection: $persona) {
                        ForEach(almacen.viajerosDe(escapada), id: \.self) { id in
                            Text(almacen.nombre(de: id, miId: almacen.miIdActual)).tag(id)
                        }
                    }
                } footer: {
                    Text("Con su visado, la agenda (reuniones con contacto y notas), quién más viaja y los gestores. Sin localizadores, asientos ni precios.")
                }

                Section {
                    Text(texto)
                        .font(.callout)
                        .textSelection(.enabled)
                } header: {
                    Text("Así se verá")
                }

                Section {
                    if let pdf {
                        ShareLink(item: pdf) {
                            Label("Compartir el PDF", systemImage: "doc.richtext")
                        }
                    } else {
                        Button {
                            pdf = PDFTexto.crear(texto: texto, nombreArchivo: "Itinerario \(escapada.titulo) \(almacen.nombre(de: persona, miId: almacen.miIdActual))")
                        } label: {
                            Label("Crear PDF", systemImage: "doc.badge.plus")
                        }
                    }
                    ShareLink(item: texto) {
                        Label("Enviar como texto", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        UIPasteboard.general.string = texto
                        copiado = true
                    } label: {
                        Label(copiado ? "Copiado" : "Copiar el texto", systemImage: copiado ? "checkmark" : "doc.on.doc")
                    }
                }
            }
            .fondoPapel()
            .navigationTitle("Itinerario del viajero")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .onAppear {
                if persona.isEmpty {
                    let viajeros = almacen.viajerosDe(escapada)
                    persona = viajeros.contains(almacen.miIdActual) ? almacen.miIdActual : (viajeros.first ?? almacen.miIdActual)
                }
            }
            .onChange(of: persona) { _, _ in
                pdf = nil
                copiado = false
            }
        }
    }
}
