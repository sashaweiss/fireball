import Foundation

struct ParseError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}

/// A value written as a single string in JSON.
protocol StringCodable: Codable, Hashable, Sendable {
    /// Throws a `ParseError` if `string` is invalid.
    init(string: String) throws
    var string: String { get }
}

extension StringCodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        do {
            try self.init(string: container.decode(String.self))
        } catch let error as ParseError {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: error.description,
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}

// MARK: -

extension KeyedDecodingContainer {
    /// Lists and flags may be left out of the JSON when empty or false.
    func decodeList<T: Decodable>(_ key: Key) throws -> [T] {
        try decodeIfPresent([T].self, forKey: key) ?? []
    }

    func decodeFlag(_ key: Key) throws -> Bool {
        try decodeIfPresent(Bool.self, forKey: key) ?? false
    }
}
