import SwiftUI
import MapKit
import CoreLocation

// ============================================================================
// EL TIEMPO DEL DÍA DEL PLAN (en la tarjeta grande de Próximas)
// Si el plan tiene sitio y falta una semana o menos, sale la previsión de ese
// día. Si el sitio se eligió de la lista al crear el plan, se usa su punto
// exacto; si no, se sitúa una vez con Apple Maps, primero cerca de donde estáis
// (se guarda en este iPhone). El tiempo viene de Open-Meteo (Tiempo.swift),
// gratis y sin clave.
// ============================================================================

enum TiempoPlan {
    /// Solo se muestra si falta una semana o menos.
    static let diasMaximos = 7

    /// ¿Toca enseñar el tiempo de este plan?
    static func toca(_ plan: PlanSuelto, hoy: Date = Date()) -> Bool {
        guard !plan.lugar.recortado.isEmpty else { return false }
        let dias = Calendar.current.dateComponents([.day], from: hoy.inicioDelDia, to: plan.fecha.inicioDelDia).day ?? -1
        return dias >= 0 && dias <= diasMaximos
    }

    /// v2: desde que se busca primero cerca de donde estáis (lo buscado antes se vuelve a buscar).
    static func claveSitio(_ lugar: String) -> String {
        "plan_sitio2_" + lugar.recortado.lowercased()
    }
}

extension Almacen {
    /// Dónde buscar primero el sitio de un plan de un día: donde estáis (si la app ya tiene
    /// permiso de ubicación; aquí nunca lo pide) o, si no, el último plan con sitio elegido.
    func cercaniaPlanes() -> CLLocationCoordinate2D? {
        if let aqui = CLLocationManager().location?.coordinate { return aqui }
        let conSitio = planes.filter { $0.sitioElegido != nil }.sorted { $0.creadoEn > $1.creadoEn }
        return conSitio.first?.sitioElegido?.coordenada
    }
}

/// Sitúa en el mapa el sitio de un plan («Teatro Real», «Cines Callao»…) y lo recuerda.
@MainActor
enum UbicadorPlanSuelto {
    private static var buscando: Set<String> = []

    /// El sitio elegido de la lista al crear el plan o, si no, el que ya se buscó por el nombre.
    static func guardado(_ plan: PlanSuelto) -> CLLocationCoordinate2D? {
        plan.sitioElegido?.coordenada ?? guardado(plan.lugar)
    }

    static func situar(_ plan: PlanSuelto) async -> CLLocationCoordinate2D? {
        if let c = plan.sitioElegido?.coordenada { return c }
        return await situar(plan.lugar)
    }

    static func guardado(_ lugar: String) -> CLLocationCoordinate2D? {
        guard let par = UserDefaults.standard.array(forKey: TiempoPlan.claveSitio(lugar)) as? [Double],
              par.count == 2 else { return nil }
        return CLLocationCoordinate2D(latitude: par[0], longitude: par[1])
    }

    static func situar(_ lugar: String) async -> CLLocationCoordinate2D? {
        if let ya = guardado(lugar) { return ya }
        let clave = TiempoPlan.claveSitio(lugar)
        guard !buscando.contains(clave) else { return nil }
        buscando.insert(clave)
        defer { buscando.remove(clave) }

        let peticion = MKLocalSearch.Request()
        peticion.naturalLanguageQuery = lugar.recortado
        // Primero cerca de donde estáis (si la app ya tiene permiso de ubicación; aquí nunca lo pide).
        if let aqui = CLLocationManager().location?.coordinate {
            peticion.region = MKCoordinateRegion(center: aqui, latitudinalMeters: 100_000, longitudinalMeters: 100_000)
        }
        guard let respuesta = try? await MKLocalSearch(request: peticion).start(),
              let sitio = respuesta.mapItems.first else { return nil }
        let c = sitio.placemark.coordinate
        UserDefaults.standard.set([c.latitude, c.longitude], forKey: clave)
        return c
    }
}

/// «☀️ Despejado · 18° / 9° · 💧 10 %» para el día del plan.
struct FilaTiempoPlan: View {
    let plan: PlanSuelto
    @ObservedObject private var tiempo = ServicioTiempo.compartido
    @State private var sitio: CLLocationCoordinate2D? = nil

    var body: some View {
        // VStack (y no Group): así la búsqueda arranca aunque aún no haya nada que enseñar.
        VStack(spacing: 0) {
            if TiempoPlan.toca(plan), let sitio,
               let p = tiempo.prevision(lat: sitio.latitude, lon: sitio.longitude, fecha: plan.fecha) {
                HStack(spacing: 10) {
                    Text(p.emoji)
                        .font(.title2)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.descripcion)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Tema.tinta)
                        Text("Máx / mín: \(p.textoTemperaturas)")
                            .font(.caption)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                    Spacer(minLength: 8)
                    if let lluvia = p.probabilidadLluvia {
                        Label("\(lluvia) %", systemImage: "drop.fill")
                            .font(.caption.bold())
                            .foregroundStyle(lluvia >= 50 ? Tema.marino : Tema.tintaSuave)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Tema.caja, in: RoundedRectangle(cornerRadius: Tema.radioCaja, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(textoAccesible(p)))
                .padding(.top, 12)
            }
        }
        .task(id: claveTarea) {
            sitio = UbicadorPlanSuelto.guardado(plan)
            guard TiempoPlan.toca(plan) else { return }
            guard let c = await UbicadorPlanSuelto.situar(plan) else { return }
            sitio = c
            await tiempo.cargar(lat: c.latitude, lon: c.longitude)
        }
    }

    /// Cambia si cambia el sitio (o su punto exacto) o si pasa a tocar enseñar el tiempo.
    private var claveTarea: String {
        let punto: String = plan.sitioElegido.map { "\($0.latitud),\($0.longitud)" } ?? ""
        return "\(plan.lugar.recortado)|\(punto)|\(TiempoPlan.toca(plan))"
    }

    private func textoAccesible(_ p: PrevisionDia) -> String {
        var partes = ["Tiempo previsto: \(p.descripcion)"]
        if let max = p.maxima { partes.append("máxima \(Int(max.rounded())) grados") }
        if let min = p.minima { partes.append("mínima \(Int(min.rounded())) grados") }
        if let lluvia = p.probabilidadLluvia { partes.append("\(lluvia) por ciento de lluvia") }
        return partes.joined(separator: ", ")
    }
}
