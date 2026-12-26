import Foundation

private func isIdentifier(_ string: String, punctuation: String) -> Bool {
    !string.isEmpty && string.unicodeScalars.allSatisfy {
        ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0)
            || punctuation.unicodeScalars.contains($0)
    }
}

/// Identifies an entry across all packs, and never changes. Readable for the
/// SRD (`srd:weapon/longsword`), a UUID for homebrew.
struct EntryID: StringCodable {
    let string: String

    /// For IDs in code, which are known to be valid.
    init(trusted string: String) {
        self.string = string
    }

    init(string: String) throws {
        guard isIdentifier(string, punctuation: ":/-") else {
            throw ParseError("invalid entry ID '\(string)'")
        }
        self.string = string
    }
}

/// Identifies a part of an entry: a resource, action, choice, option, or
/// scaling value. Unique within its entry, and never changes.
struct PartID: StringCodable {
    let string: String

    /// For IDs in code, which are known to be valid.
    init(trusted string: String) {
        self.string = string
    }

    init(string: String) throws {
        guard isIdentifier(string, punctuation: "-") else {
            throw ParseError("invalid part ID '\(string)'")
        }
        self.string = string
    }
}

/// Refers to a part of the same entry (`second-wind`) or of another one
/// (`srd:feature/monks-focus#focus`).
struct PartReference: StringCodable {
    /// Nil for the entry that contains the reference.
    let entry: EntryID?
    let part: PartID

    init(entry: EntryID?, part: PartID) {
        self.entry = entry
        self.part = part
    }

    init(string: String) throws {
        if let hash = string.firstIndex(of: "#") {
            entry = try EntryID(string: String(string[..<hash]))
            part = try PartID(string: String(string[string.index(after: hash)...]))
        } else {
            entry = nil
            part = try PartID(string: string)
        }
    }

    var string: String {
        guard let entry else { return part.string }
        return "\(entry.string)#\(part.string)"
    }
}
