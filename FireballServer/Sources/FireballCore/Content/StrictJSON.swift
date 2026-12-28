import Foundation

struct ContentIssue: Codable, Equatable, Sendable, CustomStringConvertible {
    /// The field, such as `entries[3].grants[0].amount`.
    let path: String
    let message: String

    var description: String { path.isEmpty ? message : "\(path): \(message)" }
}

struct ContentError: Error, CustomStringConvertible {
    let issues: [ContentIssue]

    init(issues: [ContentIssue]) {
        self.issues = issues
    }

    init(_ message: String) {
        issues = [ContentIssue(path: "", message: message)]
    }

    var description: String { issues.map { $0.description }.joined(separator: "\n") }
}

/// A file that says which version of its format it uses.
protocol VersionedFile: Codable {
    static var currentSchemaVersion: Int { get }
    var schemaVersion: Int { get }
}

/// Reads JSON without ignoring any fields, so that a typo is an error and saving
/// a file again never loses data. Throws `ContentError`s.
enum StrictJSON {
    private struct Version: Decodable {
        let schemaVersion: Int
    }

    static func read<T: VersionedFile>(_ type: T.Type, data: Data) throws -> T {
        let version = try decodeLeniently(Version.self, data: data).schemaVersion
        guard version == T.currentSchemaVersion else {
            throw ContentError(issues: [
                ContentIssue(path: "schemaVersion", message: "unsupported version \(version)"),
            ])
        }
        return try decode(type, data: data)
    }

    /// How files are written: readable, and in a stable order.
    static func write(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value) + Data("\n".utf8)
    }

    /// Decodes a value, and rejects fields it doesn't have.
    static func decode<T: Codable>(_ type: T.Type, data: Data) throws -> T {
        let value = try decodeLeniently(type, data: data)
        let issues = try unknownFields(data: data, value: value)
        guard issues.isEmpty else { throw ContentError(issues: issues) }
        return value
    }

    private static func decodeLeniently<T: Decodable>(_ type: T.Type, data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch let error as DecodingError {
            throw ContentError(issues: [issue(decodingError: error)])
        }
    }

    private static func issue(decodingError: DecodingError) -> ContentIssue {
        switch decodingError {
        case .keyNotFound(let key, let context):
            ContentIssue(path: path(context.codingPath + [key]), message: "missing")
        case .typeMismatch(_, let context),
             .valueNotFound(_, let context),
             .dataCorrupted(let context):
            ContentIssue(path: path(context.codingPath), message: context.debugDescription)
        @unknown default:
            ContentIssue(path: "", message: "\(decodingError)")
        }
    }

    private static func path(_ keys: [any CodingKey]) -> String {
        keys.reduce("") { path, key in
            if let index = key.intValue, key.stringValue.hasPrefix("Index") {
                return "\(path)[\(index)]"
            }
            return path.isEmpty ? key.stringValue : "\(path).\(key.stringValue)"
        }
    }

    // MARK: - Unknown fields

    /// Fields that decoding ignored, such as a misspelled optional one: those
    /// that don't survive encoding the value again. Also catches any value that
    /// would be saved differently.
    private static func unknownFields(data: Data, value: some Encodable) throws -> [ContentIssue] {
        let written = try JSONSerialization.jsonObject(with: data)
        let kept = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
        return unknownFields(written: written, kept: kept, path: "")
    }

    private static func unknownFields(
        written: Any,
        kept: Any,
        path: String,
    ) -> [ContentIssue] {
        if let written = written as? [String: Any], let kept = kept as? [String: Any] {
            return written.keys.sorted().flatMap { key -> [ContentIssue] in
                let path = path.isEmpty ? key : "\(path).\(key)"
                guard let value = written[key], !(value is NSNull) else { return [] }
                guard let keptValue = kept[key] else {
                    // The same as leaving it out.
                    if let list = value as? [Any], list.isEmpty { return [] }
                    return [ContentIssue(path: path, message: "unknown field")]
                }
                return unknownFields(written: value, kept: keptValue, path: path)
            }
        }
        if let written = written as? [Any], let kept = kept as? [Any] {
            return zip(written, kept).enumerated().flatMap { index, pair in
                unknownFields(written: pair.0, kept: pair.1, path: "\(path)[\(index)]")
            }
        }
        // UUIDs are saved in uppercase.
        if
            let written = (written as? String).flatMap({ UUID(uuidString: $0) }),
            written == (kept as? String).flatMap({ UUID(uuidString: $0) })
        {
            return []
        }
        guard (written as? NSObject) == (kept as? NSObject) else {
            return [ContentIssue(path: path, message: "can't be saved as written")]
        }
        return []
    }
}
