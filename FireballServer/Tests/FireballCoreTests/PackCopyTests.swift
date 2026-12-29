import Foundation
import Testing
@testable import FireballCore

/// Copies of whole packs, which only refer to their own entries.
struct PackCopyTests {
    /// The SRD as if it were another book, and the real ones that are here.
    private static let books: [Pack] = {
        do {
            let srd = String(decoding: try StrictJSON.write(ContentStore.srd), as: UTF8.self)
                .replacing("srd:", with: "tides:").replacing(#""srd""#, with: #""tides""#)
            return [try StrictJSON.read(Pack.self, data: Data(srd.utf8))]
                + ContentDirectoryTests.books
        } catch {
            fatalError("\(error)")
        }
    }()

    /// Every place that can refer to another entry. The first ID is the start
    /// of the second one.
    private static let references = """
    {"schemaVersion": 1, "id": "tides", "name": "Tides", "author": "Ana", "license": "Mine",
     "attribution": "By Ana", "entries": [
      {"id": "tides:a", "name": "A", "text": "", "details": {"kind": "classFeature"},
       "scaling": [{"id": "die", "name": "Die", "values": {"1": "2"}}],
       "grants": [
         {"type": "resource", "id": "uses", "name": "Uses", "maximum": "3", "recovery": []},
         {"type": "effect", "id": "glow", "name": "Glow", "grants": []}]},
      {"id": "tides:a-b", "name": "B", "tags": ["a"], "copiedFrom": ["tides:a", "srd:class/monk"],
       "text": "[A](tides:a), [B](tides:a-b), [far](reefs:x), **[Monk](srd:class/monk)** tides:a",
       "details": {"kind": "classFeature"}, "grants": [
         {"type": "entry", "entry": "tides:a"},
         {"type": "entry", "entry": "reefs:x"},
         {"type": "spell", "id": "cast", "spell": "tides:spell",
          "costs": [{"resource": "tides:a#uses", "amount": "scale ( tides:a#die)"}]},
         {"type": "spellList", "tag": "wizard-spell", "spells": ["tides:spell"]},
         {"type": "spellBonus", "damage": "1", "spells": ["tides:spell"]},
         {"type": "infusion", "items": ["tides:hook"]},
         {"type": "effect", "id": "on", "name": "On", "grants": [
           {"type": "action", "id": "act", "name": "Act", "activation": "action",
            "effect": "tides:a#glow", "roll": "1d6 + max( 1, half(scale( tides:a#die )) )",
            "costs": [{"resource": "tides:a#uses", "amount": "1"}],
            "regains": [{"resource": "tides:a#uses", "amount": "1"}]}]},
         {"type": "choice", "id": "pick", "name": "Pick", "count": "1",
          "from": {"type": "options", "options": [
            {"id": "one", "name": "One", "grants": [{"type": "entry", "entry": "tides:a"}]}]}},
         {"type": "choice", "id": "spells", "name": "Spells", "count": "scale(tides:a#die)",
          "from": {"type": "entries", "kind": "spell",
                   "castingCosts": [{"resource": "tides:a#uses", "amount": "1"}]}}]},
      {"id": "tides:spell", "name": "Wave", "text": "", "details": {"kind": "spell", "level": 1,
       "school": "evocation", "castingTime": "Action", "range": "Self", "duration": "1 hour"}},
      {"id": "tides:hook", "name": "Hook", "text": "", "details": {"kind": "gear"}},
      {"id": "tides:magic-hook", "name": "Magic Hook", "text": "", "details": {"kind": "variant",
       "item": {}, "bases": {"kind": "gear", "items": ["tides:hook"]}}},
      {"id": "tides:class", "name": "Diver", "text": "", "details": {"kind": "class", "hitDie": 8,
       "primaryAbilities": ["str"], "startingEquipment": [
         {"options": [{"items": [{"item": "tides:hook", "quantity": 1}]}]}]}},
      {"id": "tides:subclass", "name": "Deep", "text": "",
       "details": {"kind": "subclass", "class": "tides:class"}},
      {"id": "tides:race", "name": "Fish", "text": "",
       "details": {"kind": "race", "sizes": ["medium"], "speed": 30}},
      {"id": "tides:subrace", "name": "Eel", "text": "",
       "details": {"kind": "subrace", "race": "tides:race"}},
      {"id": "tides:background", "name": "Sailor", "text": "", "details": {"kind": "background",
       "startingEquipment": [{"options": [{"items": [{"item": "tides:hook", "quantity": 2}]}]}]}},
      {"id": "tides:feat", "name": "Swimmer", "text": "", "details": {"kind": "feat",
       "prerequisites": {"entries": ["tides:race", "srd:race/elf"]}}},
      {"id": "tides:old", "name": "Gills", "text": "", "details": {"kind": "racialTrait"}},
      {"id": "tides:new", "name": "Lungs", "text": "", "details": {"kind": "racialTrait"},
       "replaces": ["tides:old", "srd:feature/vanish"]}]}
    """

    private func references() throws -> Pack {
        try StrictJSON.read(Pack.self, data: Data(Self.references.utf8))
    }

    private func json(_ value: some Encodable) throws -> String {
        String(decoding: try StrictJSON.write(value), as: UTF8.self)
    }

    /// Puts the originals' IDs back. A UUID can't be part of anything else.
    private func restore(_ text: String, from copy: Pack) throws -> String {
        let originals = Dictionary(uniqueKeysWithValues: copy.entries.map {
            ($0.id.string, $0.copiedFrom[0].string)
        })
        return text.replacing(#/[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}/#) { match in
            originals[String(match.output.0)] ?? String(match.output.0)
        }
    }

    private func withoutSources(_ pack: Pack) -> [Entry] {
        pack.entries.map { entry in
            var entry = entry
            entry.copiedFrom = []
            return entry
        }
    }

    /// The same apart from IDs, with none of the originals' left.
    private func check(_ copy: Pack, of original: Pack) throws {
        #expect(copy.id != original.id && copy.entries.count == original.entries.count)
        #expect(Set(copy.entries.map { $0.id }).count == copy.entries.count)
        let text = try json(withoutSources(copy))
        #expect(try restore(text, from: copy) == json(withoutSources(original)))
        let ids = Set(original.entries.map { $0.id.string })
        let left = text.matches(of: #/["(]([A-Za-z0-9:\/-]+)[")#]/#)
            .map { String($0.output.1) }.filter { ids.contains($0) }
        #expect(left == [])
        for (entry, source) in zip(copy.entries, original.entries) {
            #expect(entry.copiedFrom.first == source.id)
            #expect(Set(entry.copiedFrom).isSuperset(of: source.copiedFrom))
        }
    }

    private func checkUse(_ copy: Pack, of original: Pack, with others: [Pack] = []) {
        for (books, disabled) in [
            (others + [original], []),
            (others + [original], [original.id]),
            (others, []),
        ] {
            let content = Content(
                srd: ContentStore.srd,
                books: books,
                homebrew: [copy],
                disabledPacks: disabled,
            )
            #expect(content.problems == [])
            #expect(content.packs.contains { $0.id == copy.id })
        }
    }

    // MARK: - References

    @Test
    func replacesEveryReference() throws {
        let original = try references()
        let copy = try original.copy(name: "Mine")
        try check(copy, of: original)
        checkUse(copy, of: original)
        #expect(copy.name == "Mine" && copy.author == "Ana")
        #expect(copy.license == "Mine" && copy.attribution == "By Ana")

        // Only the word that isn't a reference is left.
        let first = copy.entries[0].id.string
        let second = copy.entries[1]
        #expect(second.text == "[A](\(first)), [B](\(second.id.string)), [far](reefs:x), "
            + "**[Monk](srd:class/monk)** tides:a")
        #expect(try json(second).contains("max( 1, half(scale( \(first)#die )) )"))
        #expect(second.copiedFrom.map { $0.string }
            == ["tides:a-b", first, "tides:a", "srd:class/monk"])
    }

    @Test
    func copiesCopies() throws {
        let original = try references()
        let first = try original.copy(name: "First")
        let second = try first.copy(name: "Second")
        try check(second, of: first)
        checkUse(second, of: first, with: [original])
        #expect(second.entries[0].copiedFrom == [first.entries[0].id, original.entries[0].id])
    }

    @Test(arguments: books.indices)
    func copiesWholeBooks(index: Int) throws {
        let original = Self.books[index]
        let copy = try original.copy(name: "Copy")
        try check(copy, of: original)
        checkUse(copy, of: original)
    }

    // MARK: - Characters

    /// Something made for a feature works with the copy of a copy of it.
    @Test
    func copiesStandInForWhatTheyAreCopiesOf() throws {
        let pack = """
        {"schemaVersion": 1, "id": "tides", "name": "Tides", "entries": [
          {"id": "tides:pool", "name": "Pool", "text": "", "details": {"kind": "classFeature"},
           "grants": [{"type": "resource", "id": "uses", "name": "Uses", "maximum": "3",
                       "recovery": []}]},
          {"id": "tides:deep-pool", "name": "Deep Pool", "text": "",
           "copiedFrom": ["tides:pool"], "details": {"kind": "classFeature"},
           "grants": [{"type": "resource", "id": "uses", "name": "Uses", "maximum": "5",
                       "recovery": []}]},
          {"id": "tides:splash", "name": "Splash", "text": "", "details": {"kind": "classFeature"},
           "grants": [{"type": "action", "id": "act", "name": "Act", "activation": "action",
                       "costs": [{"resource": "tides:pool#uses", "amount": "1"}]}]}]}
        """
        let original = try StrictJSON.read(Pack.self, data: Data(pack.utf8))
        let copy = try original.copy(name: "Copy")
        let content = Content(srd: ContentStore.srd, homebrew: [copy])
        var fighter = try exampleFighter()
        fighter.grants = try copy.entries.dropFirst().map {
            let json = #"{"type": "entry", "entry": "\#($0.id.string)"}"#
            return try StrictJSON.decode(LeveledGrant.self, data: Data(json.utf8))
        }
        let action = Sheet.derive(character: fighter, content: content).actions
            .first { $0.name == "Act" }
        #expect(action?.isAvailable == true && action?.costs.first?.isMissing == false)
    }

    /// The same class, race, and picks give the same sheet.
    @Test(arguments: [1, 5, 20])
    func charactersWorkTheSame(level: Int) throws {
        let original = Self.books[0]
        let copy = try original.copy(name: "Copy")
        let ids = Dictionary(uniqueKeysWithValues: copy.entries.map {
            ($0.copiedFrom[0].string, $0.id.string)
        })
        let contents = [Content(srd: original), Content(srd: copy)]
        func entries(_ kind: Details.Kind) -> [Entry] {
            original.entries.filter { $0.details.kind == kind }
        }
        let races = entries(.race)
        for (index, characterClass) in entries(.characterClass).enumerated() {
            var character = PlayerCharacter(name: "Test")
            character.classes = [.init(id: characterClass.id, level: level)]
            character.race = races[index % races.count].id
            character.background = entries(.background).first?.id
            for ability in Ability.allCases { character.baseAbilities[ability] = 14 }
            for item in [Details.Kind.weapon, .armor, .gear].compactMap({ entries($0).first }) {
                character.inventory.append(.init(
                    id: UUID(),
                    item: item.id,
                    quantity: 1,
                    isEquipped: true,
                    isAttuned: false,
                ))
            }
            for _ in 0..<8 {
                let sheet = Sheet.derive(character: character, content: contents[0])
                for choice in sheet.choices where choice.answer.count < choice.count {
                    let options = choice.options.map { $0.value }
                    character.answers[choice.id] = Array(options.prefix(choice.count))
                }
            }
            let copied = try json(character).replacing(#/tides:[a-z0-9\/-]+/#) { match in
                ids[String(match.output)] ?? String(match.output)
            }
            let copiedCharacter = try PlayerCharacter.read(data: Data(copied.utf8))
            let sheet = Sheet.derive(character: character, content: contents[0])
            let copiedSheet = Sheet.derive(character: copiedCharacter, content: contents[1])
            #expect(!sheet.features.isEmpty && !sheet.isMissingContent)
            let isSame = try restore(json(copiedSheet), from: copy) == json(sheet)
            #expect(isSame, "\(characterClass.name)")
        }
    }
}
