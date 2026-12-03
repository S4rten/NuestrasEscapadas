import SwiftUI
import MapKit

// ============================================================================
// EL TIEMPO DEL DÍA DEL PLAN (en la tarjeta grande de Próximas)
// Si el plan tiene sitio y falta una semana o menos, sale la previsión de ese
// día. El sitio se sitúa una vez con Apple Maps (se guarda en este iPhone) y el
// tiempo viene de Open-Meteo (Tiempo.swift), gratis y sin clave.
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

    static func claveSitio(_ lugar: String) -> String {
        "plan_sitio_" + lugar.recortado.lowercased()
    }
}

/// Sitúa en el mapa el sitio de un plan («Teatro Real», «Cines Callao»…) y lo recuerda.
@MainActor
enum UbicadorPlanSuelto {
    private static var buscando: Set<String> = []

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
        .task(id: "\(plan.lugar.recortado)|\(TiempoPlan.toca(plan))") {
            sitio = UbicadorPlanSuelto.guardado(plan.lugar)
            guard TiempoPlan.toca(plan) else { return }
            guard let c = await UbicadorPlanSuelto.situar(plan.lugar) else { return }
            sitio = c
            await tiempo.cargar(lat: c.latitude, lon: c.longitude)
        }
    }

    private func textoAccesible(_ p: PrevisionDia) -> String {
        var partes = ["Tiempo previsto: \(p.descripcion)"]
        if let max = p.maxima { partes.append("máxima \(Int(max.rounded())) grados") }
        if let min = p.minima { partes.append("mínima \(Int(min.rounded())) grados") }
        if let lluvia = p.probabilidadLluvia { partes.append("\(lluvia) por ciento de lluvia") }
        return partes.joined(separator: ", ")
    }
}
