import Foundation

/// The version of the format that packs, characters, and settings are all in,
/// and how to read older ones.
enum Schema {
    typealias Step = @Sendable (inout JSONValue) throws -> Void

    /// Each brings a file's JSON to the next version, starting from version 1.
    /// To change the format, add one at the end.
    static let steps: [Step] = [
        { try listHitDamageAttacks(&$0) },
        // Version 3: modifiers can have `spellClasses`, and choices of spells a
        // `castingLevel`. Nothing older has them.
        { _ in },
        { try separateCoins(&$0) },
        // Version 5: inventory items can have a `name` instead of an `item`.
        // Nothing older has them.
        { _ in },
        // Version 6: characters can have an `appearance`, a `backstory`, a
        // `description`, and a `notesTab`. Nothing older has them.
        { _ in },
    ]

    static let currentVersion = steps.count + 1

    struct Migrated {
        let data: Data
        /// Whether anything but the version changed.
        let hasNewContents: Bool
    }

    /// Nil if the file is already current. Throws if it can't be used, such as a
    /// `NewerVersionError`.
    static func migrate(data: Data) throws -> Migrated? {
        let version = try version(data: data)
        guard version < currentVersion else { return nil }
        let old = try StrictJSON.decodeLeniently(JSONValue.self, data: data)
        var new = old
        try apply(steps, to: &new, from: version)
        let hasNewContents = new != old
        new["schemaVersion"] = .integer(currentVersion)
        return Migrated(
            data: try StrictJSON.write(new),
            hasNewContents: hasNewContents,
        )
    }

    /// Does those that a file in `version` needs.
    static func apply(_ steps: [Step], to file: inout JSONValue, from version: Int) throws {
        for step in steps.dropFirst(version - 1) { try step(&file) }
    }

    static func isOld(data: Data) -> Bool {
        guard let version = try? version(data: data) else { return false }
        return version < currentVersion
    }

    static func newerVersionError(data: Data) -> NewerVersionError? {
        do {
            _ = try version(data: data)
            return nil
        } catch {
            return error as? NewerVersionError
        }
    }

    private struct Version: Decodable {
        let schemaVersion: Int
    }

    private struct Name: Decodable {
        let name: String
    }

    /// Throws if this can't read it.
    private static func version(data: Data) throws -> Int {
        let version = try StrictJSON.decodeLeniently(Version.self, data: data).schemaVersion
        guard version >= 1 else {
            throw issue("schemaVersion", "must be 1 or more")
        }
        guard version <= currentVersion else { throw NewerVersionError(name: name(data: data)) }
        return version
    }

    private static func name(data: Data) -> String? {
        try? JSONDecoder().decode(Name.self, from: data).name
    }

    // MARK: - Steps

    /// Version 2: extra damage lists the attacks it's for, instead of having a
    /// `range` and `includesUnarmed`.
    private static func listHitDamageAttacks(_ file: inout JSONValue) throws {
        try file.updateObjects { grant, path in
            guard grant["type"] == .string("hitDamage") else { return }
            guard grant["attacks"] == nil else {
                throw issue("\(path).attacks", "unknown field")
            }
            let unarmed: [JSONValue] = switch grant.removeValue(forKey: "includesUnarmed") {
            case nil, .null, .bool(false): []
            case .bool(true): [.string("unarmed")]
            default: throw issue("\(path).includesUnarmed", "must be true or false")
            }
            switch grant.removeValue(forKey: "range") {
            case nil, .null:
                grant["attacks"] = .array([.string("melee"), .string("ranged")] + unarmed)
            case .string("melee"):
                grant["attacks"] = .array([.string("melee")] + unarmed)
            case .string("ranged"):
                // Unarmed Strikes are melee, so it never applied to them.
                grant["attacks"] = .array([.string("ranged")])
            default:
                throw issue("\(path).range", "must be melee or ranged")
            }
        }
    }

    /// Version 4: characters have a number of each kind of coin, instead of their
    /// worth in copper.
    private static func separateCoins(_ file: inout JSONValue) throws {
        // Packs don't have it at the top level.
        guard let value = file["copper"] else { return }
        guard case .integer(let copper) = value else {
            throw issue("copper", "must be a whole number")
        }
        guard file["coins"] == nil else { throw issue("copper", "unknown field") }
        file["copper"] = nil
        file["coins"] = .object([
            "platinum": .integer(0),
            "gold": .integer(copper / 100),
            "electrum": .integer(0),
            "silver": .integer(copper % 100 / 10),
            "copper": .integer(copper % 10),
        ])
    }

    private static func issue(_ path: String, _ message: String) -> ContentError {
        ContentError(issues: [ContentIssue(path: path, message: message)])
    }
}

// MARK: -

/// A file from a version of Fireball that's newer than this one.
struct NewerVersionError: Error, CustomStringConvertible {
    /// The pack's or character's.
    let name: String?

    var description: String {
        "\(name ?? "This file") was made with a newer version of Fireball. "
            + "Update Fireball to use it."
    }
}

// MARK: -

/// Any JSON, for changing files that don't match the types here anymore.
enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case integer(Int)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let object = try? container.decode([String: JSONValue].self) {
            self = .object(object)
        } else if let array = try? container.decode([JSONValue].self) {
            self = .array(array)
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let integer = try? container.decode(Int.self) {
            self = .integer(integer)
        } else if container.decodeNil() {
            self = .null
        } else {
            self = .number(try container.decode(Double.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let bool): try container.encode(bool)
        case .integer(let integer): try container.encode(integer)
        case .number(let number): try container.encode(number)
        case .string(let string): try container.encode(string)
        case .array(let array): try container.encode(array)
        case .object(let object): try container.encode(object)
        }
    }

    /// Nil if this isn't one.
    var string: String? {
        guard case .string(let string) = self else { return nil }
        return string
    }

    /// Nil if this isn't an object, or doesn't have it.
    subscript(key: String) -> JSONValue? {
        get {
            guard case .object(let object) = self else { return nil }
            return object[key]
        }
        set {
            guard case .object(var object) = self else { return }
            object[key] = newValue
            self = .object(object)
        }
    }

    /// Changes every object, however deep it is. `change` also gets where it is,
    /// as in a `ContentIssue`.
    mutating func updateObjects(
        path: String = "",
        _ change: (inout [String: JSONValue], String) throws -> Void,
    ) rethrows {
        switch self {
        case .null, .bool, .integer, .number, .string:
            break
        case .array(var array):
            for index in array.indices {
                try array[index].updateObjects(path: "\(path)[\(index)]", change)
            }
            self = .array(array)
        case .object(var object):
            for key in object.keys {
                let path = path.isEmpty ? key : "\(path).\(key)"
                try object[key]?.updateObjects(path: path, change)
            }
            try change(&object, path)
            self = .object(object)
        }
    }
}
