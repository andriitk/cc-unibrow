import AppKit

/// Drawing into bitmaps, to compare what two pieces of drawing code produce.
@MainActor
enum Bitmaps {
    /// `draw` runs in a `size` canvas (points, y up) at `scale` pixels per point, on a clear background.
    static func render(size: CGSize, scale: Int, _ draw: () -> Void) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int((size.width * Double(scale)).rounded(.up)),
            pixelsHigh: Int((size.height * Double(scale)).rounded(.up)), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    static func render(_ image: NSImage, scale: Int) -> NSBitmapImageRep {
        render(size: image.size, scale: scale) { image.draw(in: NSRect(origin: .zero, size: image.size)) }
    }

    /// The bitmap's bytes, row by row (RGBA).
    static func bytes(_ rep: NSBitmapImageRep) -> [UInt8] {
        guard let data = rep.bitmapData else { return [] }
        return Array(UnsafeBufferPointer(start: data, count: rep.bytesPerRow * rep.pixelsHigh))
    }

    /// The alpha of every pixel inside `rect` (points, y up).
    static func alpha(_ rep: NSBitmapImageRep, in rect: CGRect, scale: Int) -> [UInt8] {
        let all = bytes(rep)
        var result: [UInt8] = []
        let rows = Int(rect.minY * Double(scale))..<Int(rect.maxY * Double(scale))
        let columns = Int(rect.minX * Double(scale))..<Int(rect.maxX * Double(scale))
        for row in rows {
            // Bitmap rows run top to bottom.
            let line = rep.pixelsHigh - 1 - row
            for column in columns { result.append(all[line * rep.bytesPerRow + column * 4 + 3]) }
        }
        return result
    }

    static func png(_ rep: NSBitmapImageRep) -> Data? { rep.representation(using: .png, properties: [:]) }
}
