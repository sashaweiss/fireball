import Foundation
import Testing
@testable import FireballCore

/// Somewhere that the builder lets a player put a grant, and how a character
/// comes to have it.
enum Place: Hashable, CustomTestStringConvertible, Sendable {
    /// In an entry of this kind: picked, prepared, equipped, or attuned.
    case entry(Details.Kind)
    /// In a spell that an item casts.
    case spellFromItem
    /// In a spell that's only in a spellbook.
    case spellInBook
    /// In an effect that others put on the character.
    case fromOthers
    /// In an item that isn't equipped.
    case itemInPack
    /// In the player's own adjustments.
    case adjustments

    /// Whether what's there can use up the item.
    var isItem: Bool {
        switch kind {
        case .weapon, .armor, .gear, .variant: true
        case .characterClass, .subclass, .race, .subrace, .background, .feat, .classFeature,
             .racialTrait, .backgroundFeature, .spell, .rule: false
        }
    }

    /// Whether grants there can start at a level.
    var hasLevels: Bool {
        switch self {
        case .entry(let kind):
            switch kind {
            case .characterClass, .subclass, .race, .subrace, .feat, .classFeature, .racialTrait,
                 .backgroundFeature: true
            case .background, .weapon, .armor, .gear, .variant, .spell, .rule: false
            }
        case .spellFromItem, .spellInBook, .fromOthers, .itemInPack, .adjustments: false
        }
    }

    static let all = Details.Kind.allCases.map { Place.entry($0) }
        + [.spellFromItem, .spellInBook, .fromOthers, .itemInPack, .adjustments]

    var kind: Details.Kind {
        switch self {
        case .entry(let kind): kind
        case .spellFromItem, .spellInBook: .spell
        case .fromOthers: .rule
        case .itemInPack: .gear
        case .adjustments: .classFeature
        }
    }

    var testDescription: String {
        switch self {
        case .entry(let kind): kind.rawValue
        case .spellFromItem: "spellFromItem"
        case .spellInBook: "spellInBook"
        case .fromOthers: "fromOthers"
        case .itemInPack: "itemInPack"
        case .adjustments: "adjustments"
        }
    }
}

/// How a grant is nested in its entry.
enum Nesting: String, CaseIterable, Sendable {
    case direct
    case effect
    case option
    case effectInEffect
    case optionInEffect
    case effectInOption

    /// The entry's grants, with `grants` in there somewhere.
    func wrap(_ grants: String) -> String {
        switch self {
        case .direct: grants
        case .effect: Self.effect("fx", grants)
        case .option: Self.option("ch", grants)
        case .effectInEffect: Self.effect("fx", Self.effect("fx-2", grants))
        case .optionInEffect: Self.effect("fx", Self.option("ch", grants))
        case .effectInOption: Self.option("ch", Self.effect("fx", grants))
        }
    }

    private static func effect(_ id: String, _ grants: String) -> String {
        #"{"type": "effect", "id": "\#(id)", "name": "Effect \#(id)", "grants": [\#(grants)]}"#
    }

    private static func option(_ id: String, _ grants: String) -> String {
        """
        {"type": "choice", "id": "\(id)", "name": "Choice \(id)", "count": "1",
         "from": {"type": "options", "options": [
           {"id": "\(id)-option", "name": "Option", "grants": [\(grants)]}]}}
        """
    }
}

// MARK: -

/// A small set of rules around one entry, `target`, and a character who has it.
struct SheetWorld {
    static let target = EntryID(trusted: "target")

    let content: Content
    private let pack: Pack
    var character: PlayerCharacter
    let place: Place

    /// `grants` are the target's, as JSON.
    init(place: Place, grants: String, level: Int = 5) throws {
        self.place = place
        let tags = place == .entry(.spell) || place == .spellInBook ? #"["host-spell"]"# : "[]"
        // Adjustments aren't an entry, but this checks them like one.
        let entry = """
        {"id": "target", "name": "Target", "text": "", "tags": \(tags),
         "details": \(Self.details(place.kind, needsAttunement: place != .itemInPack)),
         "grants": [\(grants)]}
        """
        pack = try Self.pack(id: "test", entries: entry)
        content = Content(srd: Self.base, homebrew: [pack])
        if let problem = content.problems.first { throw ContentError(issues: problem.issues) }

        character = PlayerCharacter(name: "Test")
        character.race = EntryID(trusted: "host-race")
        character.classes = [.init(id: EntryID(trusted: "host"), level: level)]
        character.baseAbilities[.cha] = 18
        character.grants = try Self.grants(Self.ownGrants)
        for item in ["club", "bow"] { character.add(item: item) }
        try addTarget(grants: grants)
    }

    private mutating func addTarget(grants: String) throws {
        switch place {
        case .entry(.characterClass):
            character.classes = [.init(id: Self.target, level: character.level)]
        case .entry(.race): character.race = Self.target
        case .entry(.background): character.background = Self.target
        case .entry(.subrace): try pick("host-race#subrace")
        case .entry(.subclass), .entry(.feat), .entry(.classFeature), .entry(.racialTrait),
             .entry(.backgroundFeature), .entry(.rule), .entry(.spell):
            try pick("host#\(place.kind.rawValue)")
        case .entry(.weapon), .entry(.armor), .entry(.gear):
            character.add(item: Self.target.string, isAttuned: true)
        case .entry(.variant):
            character.add(item: Self.target.string, base: "club", isAttuned: true)
        case .spellFromItem: character.add(item: "staff")
        case .spellInBook:
            try pick("host#book")
            // It would be on from when it was prepared.
            let effect = try PartReference(string: "target#fx")
            if content.effect(effect) != nil { character.activeEffects = [effect] }
        case .fromOthers:
            character.appliedEffects = [try PartReference(string: "target#fx")]
        case .itemInPack: character.add(item: Self.target.string, isEquipped: false)
        case .adjustments:
            character.grants += try Self.grants(grants)
        }
    }

    private mutating func pick(_ choice: String) throws {
        character.answers[try ChoiceKey(string: choice)] = [Self.target.string]
    }

    /// With the target's pack turned off.
    var contentWithoutTarget: Content {
        Content(srd: Self.base, homebrew: [pack], disabledPacks: [pack.id])
    }

    func sheet() -> Sheet { Sheet.derive(character: character, content: content) }

    /// Turns on every effect the target has, and answers its choices, including
    /// any that those lead to. Returns the sheet with all of it.
    @discardableResult
    mutating func settle() throws -> Sheet {
        let source = place == .adjustments ? ActiveGrants.ownID : Self.target
        for _ in 0..<6 {
            let sheet = sheet()
            let effects = sheet.effects.filter { $0.source.id == source && !$0.isActive }
            let choices = sheet.choices.filter {
                $0.source.id == source && $0.answer.count < min($0.count, $0.options.count)
            }
            if effects.isEmpty, choices.isEmpty { return sheet }
            // `SheetExerciser` does this with changes, which is slower.
            character.activeEffects += effects.map { $0.id }
            for choice in choices {
                character.answers[choice.id] = choice.options.prefix(choice.count).map { $0.value }
            }
        }
        throw ParseError("the target's effects and choices never end")
    }

    mutating func apply(_ change: CharacterChange) throws {
        try change.apply(to: &character, content: content)
    }

    // MARK: - Entries

    static func grants(_ json: String) throws -> [LeveledGrant] {
        try StrictJSON.decode([LeveledGrant].self, data: Data("[\(json)]".utf8))
    }

    private static func pack(id: String, entries: String) throws -> Pack {
        let json = """
        {"schemaVersion": \(Schema.currentVersion), "id": "\(id)", "name": "\(id)", "entries": [\(entries)]}
        """
        return try StrictJSON.read(Pack.self, data: Data(json.utf8))
    }

    private static func details(_ kind: Details.Kind, needsAttunement: Bool = true) -> String {
        let item = #""item": {"requiresAttunement": true}"#
        let fields = switch kind {
        case .characterClass: """
            "hitDie": 8, "primaryAbilities": ["cha"],
            "spellcasting": {"ability": "cha", "slots": "full", "canCastRituals": true}
            """
        case .subclass: #""class": "host""#
        case .race: #""sizes": ["medium"], "speed": 30"#
        case .subrace: #""race": "host-race""#
        case .background, .feat, .classFeature, .racialTrait, .backgroundFeature, .rule: ""
        case .weapon: """
            "category": "simple", "range": "melee", "properties": [],
            "damage": {"amount": "1d6", "type": "bludgeoning"}, \(item)
            """
        case .armor: #""category": "light", "armorClass": 11, \#(item)"#
        case .gear: #""requiresAttunement": \#(needsAttunement)"#
        case .variant: #""bases": {"kind": "weapon"}, \#(item)"#
        case .spell: """
            "level": 1, "school": "evocation", "castingTime": "Action", "range": "60 feet",
            "duration": "Instantaneous", "isRitual": true
            """
        }
        return "{\"kind\": \"\(kind.rawValue)\"\(fields.isEmpty ? "" : ", \(fields)")}"
    }

    /// Something for each kind of grant to work on.
    private static let ownGrants = """
    {"type": "proficiency", "proficiency": "skill.athletics"},
    {"type": "entry", "entry": "bolt"},
    {"type": "choice", "id": "learn", "name": "Learn", "count": "1", "isOptional": true,
     "from": {"type": "entries", "kind": "spell", "tags": ["host-list"]}}
    """

    private static let base: Pack = {
        do {
            return try pack(id: "srd", entries: entries)
        } catch {
            fatalError("\(error)")
        }
    }()

    private static let entries: String = {
        func pick(_ kind: Details.Kind, tags: String = "") -> String {
            """
            {"type": "choice", "id": "\(kind.rawValue)", "name": "\(kind.rawValue)", "count": "1",
             "isOptional": true,
             "from": {"type": "entries", "kind": "\(kind.rawValue)", "tags": [\(tags)]}}
            """
        }
        let kinds: [Details.Kind] = [
            .subclass,
            .feat,
            .classFeature,
            .racialTrait,
            .backgroundFeature,
            .rule,
        ]
        let picks = kinds.map { pick($0) } + [pick(.spell, tags: #""host-spell""#)]
        func spell(_ id: String, level: Int, tags: String = "", grants: String = "") -> String {
            """
            {"id": "\(id)", "name": "\(id)", "text": "", "tags": [\(tags)],
             "details": {"kind": "spell", "level": \(level), "school": "evocation",
                         "castingTime": "Action", "range": "60 feet",
                         "duration": "Instantaneous"},
             "grants": [\(grants)]}
            """
        }
        func weapon(_ id: String, range: String) -> String {
            """
            {"id": "\(id)", "name": "\(id)", "text": "",
             "details": {"kind": "weapon", "category": "simple", "range": "\(range)",
                         "properties": [], "damage": {"amount": "1d4", "type": "bludgeoning"},
                         "item": {}}}
            """
        }
        return [
            """
            {"id": "host", "name": "Host", "text": "",
             "details": \(details(.characterClass)),
             "grants": [\(picks.joined(separator: ", ")),
               {"type": "choice", "id": "book", "name": "Book", "count": "1", "isOptional": true,
                "from": {"type": "entries", "kind": "spell", "tags": ["host-spell"],
                         "isRitualOnly": true}}]}
            """,
            """
            {"id": "plain", "name": "Plain", "text": "",
             "details": {"kind": "class", "hitDie": 8, "primaryAbilities": []}}
            """,
            """
            {"id": "plain-race", "name": "Plain", "text": "",
             "details": {"kind": "race", "sizes": ["medium"], "speed": 30}}
            """,
            """
            {"id": "plain-background", "name": "Plain", "text": "",
             "details": {"kind": "background"}}
            """,
            """
            {"id": "host-race", "name": "Host", "text": "", "details": \(details(.race)),
             "grants": [\(pick(.subrace))]}
            """,
            #"{"id": "extra", "name": "Extra", "text": "", "details": {"kind": "classFeature"}}"#,
            #"{"id": "thing", "name": "Thing", "text": "", "details": {"kind": "gear"}}"#,
            """
            {"id": "staff", "name": "Staff", "text": "", "details": {"kind": "gear"},
             "grants": [{"type": "spell", "id": "cast", "spell": "target"}]}
            """,
            weapon("club", range: "melee"),
            weapon("bow", range: "ranged"),
            spell("bolt", level: 0, grants: """
            {"type": "action", "id": "bolt", "name": "Bolt", "activation": "action",
             "attack": {"kind": "spell", "range": "ranged"},
             "save": {"ability": "dex", "dc": "spellDC"},
             "damage": [{"amount": "1d10", "type": "fire"}]}
            """),
            spell("missile", level: 1),
            spell("listed", level: 1, tags: #""host-list""#),
        ].joined(separator: ",\n")
    }()
}

// MARK: -

extension PlayerCharacter {
    mutating func add(
        item: String,
        base: String? = nil,
        isEquipped: Bool = true,
        isAttuned: Bool = false,
    ) {
        inventory.append(InventoryItem(
            id: UUID(),
            item: EntryID(trusted: item),
            base: base.map { EntryID(trusted: $0) },
            quantity: 1,
            isEquipped: isEquipped,
            isAttuned: isAttuned,
        ))
    }
}
