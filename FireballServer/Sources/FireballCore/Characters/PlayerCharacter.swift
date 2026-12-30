import Foundation

/// A character's choices and current state. Everything else on the sheet is
/// derived from this and the rules content.
struct PlayerCharacter: VersionedFile, Equatable, Identifiable, Sendable {
    struct ClassLevel: Codable, Equatable, Sendable {
        let id: EntryID
        var level: Int
        /// What the Hit Die gave at each level in the class, before
        /// Constitution. Those that aren't here gave the usual amount.
        var hitPoints: [Int: Int]?
    }

    struct InventoryItem: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        /// Nil for one that's only the player's own text, in `name`.
        let item: EntryID?
        /// For one that's only text.
        var name: String?
        /// For a variant, the item it's a version of.
        var base: EntryID?
        var quantity: Int
        var isEquipped: Bool
        var isAttuned: Bool
        /// For an item that has one of the character's infusions.
        var infusion: ActiveInfusion?
        /// The player's own. Nil instead of empty.
        var note: String?
        /// The `InventoryTab` it's in. Nil for what the character carries,
        /// which includes everything equipped or infused.
        var tab: UUID?

        /// Whether it does nothing for the character, since someone else has it.
        var isElsewhere: Bool { infusion?.isCarriedByOther == true }
    }

    /// Somewhere to keep items, such as a bag or a camp. It only organizes
    /// them: they work the same in all of them.
    struct InventoryTab: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        var name: String
    }

    /// Ending it turns the item back into its `base`. Newer ones are later in
    /// the inventory.
    struct ActiveInfusion: Codable, Equatable, Sendable {
        /// The entry that grants the infusion.
        let feature: EntryID
        /// Whether `base` was in the inventory, to go back there afterward.
        let isOwnItem: Bool
        var isCarriedByOther: Bool
    }

    /// The tabs of the sheet's Notes panel.
    enum NotesTab: String, Codable, Sendable {
        case backstory
        case description
        case notes
    }

    /// How the sheet looks.
    struct Appearance: Codable, Equatable, Sendable {
        enum Theme: String, Codable, Sendable {
            case light
            case dark
        }

        /// Nil for the site's.
        var theme: Theme?
        /// Such as `#3a7bd5`. Nil for the usual one.
        var accent: String?
        /// Images in `characters/images/`, by file name. A `data:` URL instead
        /// for one that isn't saved there yet, such as in an exported file.
        var portrait: String?
        var background: String?

        var images: [String] { [portrait, background].compactMap { $0 } }

        var issues: [ContentIssue] {
            var issues: [ContentIssue] = []
            if let accent, !Self.isColor(accent) {
                issues.append(ContentIssue(path: "accent", message: "must be a color like #3a7bd5"))
            }
            for (image, path) in [(portrait, "portrait"), (background, "background")] {
                guard let image, !CharacterImages.isName(image), !image.hasPrefix("data:") else {
                    continue
                }
                issues.append(ContentIssue(path: path, message: "must be an image"))
            }
            return issues
        }

        private static func isColor(_ text: String) -> Bool {
            text.count == 7 && text.first == "#" && text.dropFirst().allSatisfy { $0.isHexDigit }
        }
    }

    /// How many of each. They're only exchanged when the player does.
    struct Coins: Codable, Equatable, Sendable {
        var platinum = 0
        var gold = 0
        var electrum = 0
        var silver = 0
        var copper = 0

        static func +(left: Coins, right: Coins) -> Coins {
            Coins(
                platinum: left.platinum + right.platinum,
                gold: left.gold + right.gold,
                electrum: left.electrum + right.electrum,
                silver: left.silver + right.silver,
                copper: left.copper + right.copper,
            )
        }
    }

    let schemaVersion: Int
    private(set) var id: UUID
    var name: String
    var race: EntryID?
    var background: EntryID?
    /// The first is the class the character started in.
    var classes: [ClassLevel]
    /// Before any increases.
    var baseAbilities: [Ability: Int]
    /// Answers to the choices that entries grant.
    var answers: [ChoiceKey: [String]]
    var inventory: [InventoryItem]
    /// Besides what the character carries. Nil instead of empty.
    var inventoryTabs: [InventoryTab]?
    var coins: Coins
    /// The class and background whose starting equipment was added.
    var takenEquipment: [EntryID]?
    /// The player's own adjustments, for anything the rules content misses.
    var grants: [LeveledGrant]
    var notes: String
    /// The player's own. Nil instead of empty.
    var backstory: String?
    /// How the character looks, in the player's words. Nil instead of empty.
    var description: String?
    /// The one last shown. Nil for Notes.
    var notesTab: NotesTab?
    /// Nil for the usual layout.
    var layout: SheetLayout?
    /// Nil for the usual look.
    var appearance: Appearance?

    // Amounts used, not left, so that a new maximum needs no fix-up.
    var damageTaken: Int
    var temporaryHitPoints: Int
    /// Added to the maximum, until the player clears it.
    var hitPointModifier: Int?
    /// The maximum, whatever else would change it.
    var hitPointOverride: Int?
    var hitDiceUsed: [EntryID: Int]
    var resourcesUsed: [PartReference: Int]
    /// By spell level.
    var spellSlotsUsed: [Int: Int]
    var pactSlotsUsed: Int
    /// The character's own effects that are on.
    var activeEffects: [PartReference]
    /// Conditions, and effects that others put on the character.
    var appliedEffects: [PartReference]?

    /// The chosen subrace of the character's race.
    func subrace(content: Content) -> Entry? {
        answers.values.joined().lazy.compactMap { content.entries[EntryID(trusted: $0)] }.first {
            guard case .subrace(let subrace) = $0.details else { return false }
            return subrace.race == race
        }
    }

    init(name: String) {
        schemaVersion = Schema.currentVersion
        id = UUID()
        self.name = name
        classes = []
        baseAbilities = Dictionary(uniqueKeysWithValues: Ability.allCases.map { ($0, 10) })
        answers = [:]
        inventory = []
        coins = Coins()
        grants = []
        notes = ""
        damageTaken = 0
        temporaryHitPoints = 0
        hitDiceUsed = [:]
        resourcesUsed = [:]
        spellSlotsUsed = [:]
        pactSlotsUsed = 0
        activeEffects = []
    }

    var level: Int { classes.reduce(0) { $0 + $1.level } }
    var attunedItems: Int { inventory.count { $0.isAttuned } }

    /// The same character with a new ID, to have next to the original.
    func copy() -> PlayerCharacter {
        var copy = self
        copy.id = UUID()
        copy.name += " (copy)"
        return copy
    }

    /// The name, with only what works in any system's file names.
    var fileName: String {
        let name = name.map { $0.isLetter || $0.isNumber || "-_.,'’()&!".contains($0) ? $0 : " " }
        var result = String(name).split(separator: " ").joined(separator: " ")
        // Hidden on a Mac.
        result = String(result.drop { $0 == "." || $0 == " " })
        // Systems limit names to 255 bytes, and Windows limits the whole path.
        while result.utf8.count > 80 { result.removeLast() }
        // Windows drops these.
        while let last = result.last, last == "." || last == " " { result.removeLast() }
        guard !result.isEmpty else { return "Character" }
        // Windows reserves these, whatever follows the dot.
        let device = result.prefix { $0 != "." }.uppercased()
        let isNumbered = device.count == 4 && device.last?.isNumber == true
            && (device.hasPrefix("COM") || device.hasPrefix("LPT"))
        let isReserved = isNumbered || ["CON", "PRN", "AUX", "NUL"].contains(device)
        return isReserved ? "_\(result)" : result
    }

    static let hitPointRolls = 1...100
    static let hitPointModifiers = -10000...10000
    static let hitPointOverrides = 1...10000

    static func read(data: Data) throws -> PlayerCharacter {
        let character = try StrictJSON.read(PlayerCharacter.self, data: data)
        let issues = character.issues
        guard issues.isEmpty else { throw ContentError(issues: issues) }
        return character
    }

    /// Numbers that are out of range.
    private var issues: [ContentIssue] {
        var issues: [ContentIssue] = []
        func check(_ number: Int, _ range: ClosedRange<Int>, path: String) {
            guard !range.contains(number) else { return }
            issues.append(ContentIssue(
                path: path,
                message: "must be \(range.lowerBound) to \(range.upperBound)",
            ))
        }
        let amounts = 0...1_000_000_000
        for (index, characterClass) in classes.enumerated() {
            check(characterClass.level, 1...20, path: "classes[\(index)].level")
            for (level, amount) in characterClass.hitPoints ?? [:] {
                let path = "classes[\(index)].hitPoints"
                check(level, 1...20, path: path)
                check(amount, Self.hitPointRolls, path: "\(path).\(level)")
            }
            if classes[..<index].contains(where: { $0.id == characterClass.id }) {
                issues.append(ContentIssue(path: "classes[\(index)].id", message: "listed twice"))
            }
        }
        if issues.isEmpty { check(level, 0...20, path: "classes") }
        for (ability, score) in baseAbilities {
            check(score, 1...30, path: "baseAbilities.\(ability.rawValue)")
        }
        for (index, item) in inventory.enumerated() {
            check(item.quantity, 1...1_000_000, path: "inventory[\(index)].quantity")
            if (item.item == nil) == (item.name == nil) {
                issues.append(ContentIssue(
                    path: "inventory[\(index)]",
                    message: "needs either an item or a name",
                ))
            }
        }
        for (count, coin) in [
            (coins.platinum, "platinum"),
            (coins.gold, "gold"),
            (coins.electrum, "electrum"),
            (coins.silver, "silver"),
            (coins.copper, "copper"),
        ] {
            check(count, amounts, path: "coins.\(coin)")
        }
        check(damageTaken, amounts, path: "damageTaken")
        check(temporaryHitPoints, amounts, path: "temporaryHitPoints")
        if let hitPointModifier {
            check(hitPointModifier, Self.hitPointModifiers, path: "hitPointModifier")
        }
        if let hitPointOverride {
            check(hitPointOverride, Self.hitPointOverrides, path: "hitPointOverride")
        }
        for (id, used) in hitDiceUsed { check(used, amounts, path: "hitDiceUsed.\(id.string)") }
        for (level, used) in spellSlotsUsed {
            check(used, amounts, path: "spellSlotsUsed.\(level)")
        }
        check(pactSlotsUsed, amounts, path: "pactSlotsUsed")
        for issue in appearance?.issues ?? [] {
            issues.append(ContentIssue(path: "appearance.\(issue.path)", message: issue.message))
        }
        for (id, used) in resourcesUsed {
            check(used, amounts, path: "resourcesUsed.\(id.string)")
        }
        return issues
    }
}

/// Identifies one occurrence of a choice. An entry can be gained more than
/// once, such as a feat chosen at two levels, so this includes the choices that
/// led to it: `srd:class/fighter#feat-4>srd:feat/skilled#skills`.
struct ChoiceKey: StringCodable {
    let path: [PartReference]

    init(parent: ChoiceKey?, entry: EntryID, choice: PartID) {
        path = (parent?.path ?? []) + [PartReference(entry: entry, part: choice)]
    }

    init(string: String) throws {
        path = try string.split(separator: ">", omittingEmptySubsequences: false).map {
            let reference = try PartReference(string: String($0))
            guard reference.entry != nil else { throw ParseError("invalid choice '\(string)'") }
            return reference
        }
    }

    var string: String { path.map { $0.string }.joined(separator: ">") }
}
