import Foundation

extension Pack {
    /// A homebrew pack with the same entries, which refer to each other instead
    /// of to the originals.
    func copy(name: String) throws -> Pack {
        let ids = Dictionary(
            entries.map { ($0.id, EntryID(trusted: UUID().uuidString)) },
            uniquingKeysWith: { first, _ in first },
        )
        var pack = Pack(id: UUID().uuidString, name: name)
        pack.author = author
        pack.version = version
        pack.license = license
        pack.attribution = attribution
        pack.entries = zip(entries, try Entry.replacing(ids, in: entries)).map { original, copy in
            var copy = copy
            // It stands in for the originals, and for their copies too, since
            // that's what the other entries here refer to now.
            copy.copiedFrom = [original.id] + original.copiedFrom.flatMap { id in
                [ids[id], id].compactMap { $0 }
            }
            return copy
        }
        return pack
    }
}

// MARK: -

extension Entry {
    /// The same entries, but with other IDs everywhere, links included.
    static func replacing(_ ids: [EntryID: EntryID], in entries: [Entry]) throws -> [Entry] {
        let encoder = JSONEncoder()
        encoder.userInfo[.replacedIDs] = ids
        return try JSONDecoder().decode([Entry].self, from: encoder.encode(entries)).map { entry in
            var entry = entry
            entry.text = replaceLinks(in: entry.text, ids: ids)
            return entry
        }
    }

    private static func replaceLinks(in text: String, ids: [EntryID: EntryID]) -> String {
        text.replacing(#/\]\(([^()]*)\)/#) { link in
            let target = String(link.output.1)
            return "](\(ids[EntryID(trusted: target)]?.string ?? target))"
        }
    }
}

// MARK: -

extension CodingUserInfoKey {
    /// An `[EntryID: EntryID]` of those to write differently, wherever they are.
    static let replacedIDs = CodingUserInfoKey(rawValue: "replacedIDs")!
}
