import AppKit
import ImageIO
import UniformTypeIdentifiers

struct PastedPicture: Identifiable {
    let id = UUID()
    let preview: NSImage
    let data: Data
    let mediaType: String

    static func read(from pasteboard: NSPasteboard) -> [Self] {
        (pasteboard.pasteboardItems ?? []).compactMap { item in
            let source: CGImageSource?
            if let path = item.string(forType: .fileURL), let url = URL(string: path), url.isFileURL {
                source = CGImageSourceCreateWithURL(url as CFURL, nil)
            } else if let type = item.types.first(where: { UTType($0.rawValue)?.conforms(to: .image) == true }),
                      let bytes = item.data(forType: type) {
                source = CGImageSourceCreateWithData(bytes as CFData, nil)
            } else {
                return nil
            }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1600
            ]
            guard let source,
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            let bitmap = NSBitmapImageRep(cgImage: image)
            let preview = NSImage(cgImage: image, size: .zero)
            if let png = bitmap.representation(using: .png, properties: [:]), png.count <= 5_000_000 {
                return Self(preview: preview, data: png, mediaType: "image/png")
            }
            guard let jpeg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else { return nil }
            return Self(preview: preview, data: jpeg, mediaType: "image/jpeg")
        }
    }
}
