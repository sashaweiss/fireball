import Foundation

private struct StringCodingKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }

    init(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        return nil
    }
}

struct ParseError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}

/// A value written as a single string in JSON.
protocol StringCodable: Codable, CodingKeyRepresentable, Hashable, Sendable {
    /// Throws a `ParseError` if `string` is invalid.
    init(string: String) throws
    var string: String { get }
    /// The same value, for a copy of what it refers to.
    func replacing(_ ids: [EntryID: EntryID]) throws -> Self
}

extension StringCodable {
    // Lets dictionaries with these keys be written as objects.
    var codingKey: any CodingKey { StringCodingKey(stringValue: string) }

    func replacing(_ ids: [EntryID: EntryID]) -> Self { self }

    init?(codingKey: some CodingKey) {
        try? self.init(string: codingKey.stringValue)
    }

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
        let ids = encoder.userInfo[.replacedIDs] as? [EntryID: EntryID]
        try container.encode(ids.map { try replacing($0) }?.string ?? string)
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
