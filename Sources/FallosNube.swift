import SwiftUI

// ============================================================================
// FALLOS AL GUARDAR EN LA NUBE
// Si la nube no acepta un cambio (por las reglas, porque ya no existe, porque una
// foto es demasiado grande…), el cambio aparece y desaparece. Antes solo quedaba
// un instante en el estado de la nube; ahora:
//  · sale abajo un aviso unos segundos con lo que ha pasado, en claro;
//  · los últimos 20 quedan en Ajustes › Diagnóstico › Fallos al guardar.
// Almacen.registrarFallo es quien los apunta.
// ============================================================================

struct FalloNube: Identifiable, Equatable {
    let id = UUID()
    let fecha: Date
    /// Lo que se intentaba («guardar», «borrar la escapada»…).
    let accion: String
    /// Qué ha pasado, en claro.
    let mensaje: String

    var texto: String { "No se pudo \(accion): \(mensaje)" }

    init(accion: String, error: Error, fecha: Date = Date()) {
        let ns = error as NSError
        self.fecha = fecha
        self.accion = accion
        self.mensaje = FalloNube.mensaje(dominio: ns.domain, codigo: ns.code, descripcion: ns.localizedDescription)
    }

    /// Los códigos de error de Firestore, contados para personas.
    static func mensaje(dominio: String, codigo: Int, descripcion: String) -> String {
        guard dominio == "FIRFirestoreErrorDomain" else { return descripcion }
        switch codigo {
        case 3: return "los datos no son válidos (por ejemplo, una foto o un billete demasiado grande)."
        case 4, 14: return "la nube no contesta. Se volverá a intentar cuando haya conexión."
        case 5: return "ya no existe: puede que otra persona lo haya borrado mientras tanto."
        case 7: return "la nube no lo ha permitido (no tienes permiso para eso o faltan las reglas nuevas de Firestore)."
        case 8: return "se ha llegado al límite gratuito de la nube por hoy. Mañana vuelve a funcionar."
        case 16: return "este iPhone no ha iniciado sesión en la nube. Cierra la app y vuelve a abrirla."
        default: return descripcion
        }
    }
}

/// Aviso de abajo: «No se pudo guardar: …». Se va solo a los pocos segundos.
struct AvisoFalloNube: View {
    @Environment(Almacen.self) var almacen

    var body: some View {
        ZStack {
            if let f = almacen.falloVisible {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.icloud")
                        .foregroundStyle(Color.white.opacity(0.9))
                    Text(f.texto)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.white)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { almacen.olvidarFalloVisible(f.id) }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.white.opacity(0.9))
                    }
                    .accessibilityLabel("Cerrar el aviso")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color.red.opacity(0.88), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: Color.black.opacity(0.2), radius: 10, x: 0, y: 4)
                .padding(.horizontal, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: f.id) {
                    try? await Task.sleep(nanoseconds: 8_000_000_000)
                    if Task.isCancelled { return }
                    withAnimation(.easeInOut(duration: 0.2)) { almacen.olvidarFalloVisible(f.id) }
                }
                .onAppear {
                    UIAccessibility.post(notification: .announcement, argument: f.texto)
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: almacen.falloVisible?.id)
    }
}

/// Ajustes › Diagnóstico: los últimos cambios que la nube no ha aceptado.
struct SeccionFallosNube: View {
    @Environment(Almacen.self) var almacen

    var body: some View {
        Section {
            if almacen.fallos.isEmpty {
                Text("Ninguno desde que se abrió la app.")
                    .foregroundStyle(Tema.tintaSuave)
            } else {
                ForEach(almacen.fallos) { f in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(f.texto)
                            .font(.subheadline)
                        Text(f.fecha.formatted(date: .abbreviated, time: .standard))
                            .font(.caption)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                    .textSelection(.enabled)
                }
            }
        } header: {
            Text("Fallos al guardar")
        } footer: {
            Text("Cambios que la nube no ha aceptado (los últimos 20, desde que se abrió la app). Si se repite «no lo ha permitido», revisad que las reglas de Firestore publicadas son las últimas.")
        }
    }
}
