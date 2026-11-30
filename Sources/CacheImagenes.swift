import UIKit
import ImageIO

// ============================================================================
// IMÁGENES YA PREPARADAS (fotos de los retos y billetes)
// Antes, cada vez que se redibujaba una miniatura se volvía a descodificar la
// foto entera (hasta 1600 px) para enseñarla en 48 puntos. Ahora:
//  · Las miniaturas se hacen del tamaño justo de la pantalla (mucho más
//    rápido y con mucha menos memoria).
//  · Las fotos a pantalla completa se descodifican una sola vez.
// Todo queda en memoria (como mucho ~80 MB). Si el iPhone necesita memoria,
// se libera solo y se vuelve a preparar cuando haga falta.
// ============================================================================

enum CacheImagenes {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 80 * 1024 * 1024
        return c
    }()

    /// Miniatura para un hueco de `ladoPixeles` × `ladoPixeles` (lo cubre entero, para `scaledToFill`).
    /// `clave` identifica la imagen (si la imagen cambia, la clave también debe cambiar).
    static func miniatura(_ datos: Data, clave: String, ladoPixeles: CGFloat) -> UIImage? {
        let lado = max(1, Int(ladoPixeles.rounded(.up)))
        let llave = "\(clave)#\(lado)" as NSString
        if let hecha = cache.object(forKey: llave) { return hecha }

        let opcionesFuente = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let fuente = CGImageSourceCreateWithData(datos as CFData, opcionesFuente) else { return nil }

        // Que el lado corto cubra el hueco: el lado largo se pide en proporción.
        var maximo = Double(lado)
        if let propiedades = CGImageSourceCopyPropertiesAtIndex(fuente, 0, nil) as? [String: Any],
           let ancho = (propiedades[kCGImagePropertyPixelWidth as String] as? NSNumber)?.doubleValue,
           let alto = (propiedades[kCGImagePropertyPixelHeight as String] as? NSNumber)?.doubleValue,
           ancho > 0, alto > 0 {
            maximo = maximo * max(ancho, alto) / min(ancho, alto)
        }

        let opcionesMiniatura = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maximo.rounded(.up))
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(fuente, 0, opcionesMiniatura) else { return nil }

        let imagen = UIImage(cgImage: cg)
        cache.setObject(imagen, forKey: llave, cost: cg.bytesPerRow * cg.height)
        return imagen
    }

    /// La imagen entera, ya descodificada (para verla a pantalla completa o compartirla).
    static func completa(_ datos: Data, clave: String) -> UIImage? {
        let llave = "\(clave)#completa" as NSString
        if let hecha = cache.object(forKey: llave) { return hecha }
        guard let original = UIImage(data: datos) else { return nil }
        let lista = original.preparingForDisplay() ?? original
        let coste = lista.cgImage.map { $0.bytesPerRow * $0.height } ?? datos.count
        cache.setObject(lista, forKey: llave, cost: coste)
        return lista
    }
}
