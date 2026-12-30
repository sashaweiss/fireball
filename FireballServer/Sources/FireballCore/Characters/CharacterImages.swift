import Foundation

/// Characters' portraits and backgrounds, in `characters/images/`. Each file
/// has a new name, so a name always means the same image.
struct CharacterImages {
    private static let types = ["png": "image/png", "jpg": "image/jpeg", "webp": "image/webp"]
    private static let maximumSize = 10 * 1024 * 1024

    let directory: URL

    /// Whether `name` could be one of these files' names.
    static func isName(_ name: String) -> Bool {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 2 && UUID(uuidString: String(parts[0])) != nil
            && parts[0] == parts[0].lowercased() && types[String(parts[1])] != nil
    }

    /// Saves an image from a `data:` URL, and returns its file name.
    func save(dataURL: String) throws -> String {
        guard
            dataURL.hasPrefix("data:"),
            let comma = dataURL.firstIndex(of: ","),
            dataURL[..<comma].hasSuffix(";base64"),
            let data = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...]))
        else { throw CharacterChange.Rejection("the image can't be read") }
        guard data.count <= Self.maximumSize else {
            throw CharacterChange.Rejection("the image is larger than 10 MB")
        }
        guard let type = Self.type(data: data) else {
            throw CharacterChange.Rejection("the image must be a PNG, JPEG, or WebP")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "\(UUID().uuidString.lowercased()).\(type)"
        try data.write(to: directory.appendingPathComponent(name), options: .atomic)
        return name
    }

    /// Nil if there's no such image.
    func read(name: String) -> (data: Data, contentType: String)? {
        guard
            Self.isName(name),
            let type = Self.types[(name as NSString).pathExtension],
            let data = try? Data(contentsOf: directory.appendingPathComponent(name))
        else { return nil }
        return (data, type)
    }

    /// The image as a `data:` URL, for an exported file. Nil if it's missing.
    func dataURL(name: String) -> String? {
        read(name: name).map { "data:\($0.contentType);base64,\($0.data.base64EncodedString())" }
    }

    func remove(name: String) {
        guard Self.isName(name) else { return }
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
    }

    /// From the first bytes, which say what the file is whatever its name.
    private static func type(data: Data) -> String? {
        let bytes = [UInt8](data.prefix(12))
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if bytes.starts(with: [0xFF, 0xD8, 0xFF]) { return "jpg" }
        if
            bytes.count == 12,
            bytes[0..<4] == [0x52, 0x49, 0x46, 0x46],
            bytes[8..<12] == [0x57, 0x45, 0x42, 0x50]
        {
            return "webp"
        }
        return nil
    }
}
