import Foundation

private func isIdentifier(_ string: String, punctuation: String) -> Bool {
    !string.isEmpty && string.unicodeScalars.allSatisfy {
        ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0)
            || punctuation.unicodeScalars.contains($0)
    }
}

/// Identifies an entry across all packs, and never changes. Readable for the
/// SRD (`srd:weapon/longsword`), a UUID for what's made here.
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

    func replacing(_ ids: [EntryID: EntryID]) -> EntryID { ids[self] ?? self }

    /// Nil if it's a UUID.
    var pack: String? {
        string.contains(":") ? string.split(separator: ":").first.map { String($0) } : nil
    }

    /// For content that's missing: "Staff of Flowers" for
    /// `xge:magic-item/staff-of-flowers`.
    var nameFromID: String {
        guard pack != nil, let slug = string.split(separator: "/").last else {
            return "Missing homebrew"
        }
        return slug.split(separator: "-").enumerated().map { index, word in
            index > 0 && ["and", "of", "the"].contains(word) ? String(word) : word.capitalized
        }.joined(separator: " ")
    }
}

/// Identifies a part of an entry: a resource, action, choice, option, or
/// scaling value. Unique within its entry, and never changes.
struct PartID: StringCodable {
    /// For the effect that turns on an entry's situational grants.
    static let situational = PartID(trusted: "situational")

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
/// (`srd:feature/ki#ki`).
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

    func replacing(_ ids: [EntryID: EntryID]) -> PartReference {
        PartReference(entry: entry.map { $0.replacing(ids) }, part: part)
    }

    var string: String {
        guard let entry else { return part.string }
        return "\(entry.string)#\(part.string)"
    }
}
