import Foundation
import Testing
@testable import FireballCore

/// The rules that `SheetPlacementTests` and `SheetStateTests` check, for
/// everything in the SRD, and in the other books if they're there.
struct SheetContentTests {
    /// The tests run this many parts at once.
    private static let parts = 0..<10

    private static let hosts = """
    [{"id": "host", "name": "Host", "text": "",
      "details": {"kind": "class", "hitDie": 8, "primaryAbilities": ["int"],
        "spellcasting": {"ability": "int", "slots": "full", "canCastRituals": true}},
      "grants": [{"type": "proficiency", "proficiency": "skill.athletics"}]},
     {"id": "pact-host", "name": "Host", "text": "",
      "details": {"kind": "class", "hitDie": 8, "primaryAbilities": ["cha"],
        "spellcasting": {"ability": "cha", "slots": "pact"}}}]
    """

    private static let content: Content = {
        do {
            var srd = ContentStore.srd
            srd.entries += try StrictJSON.decode([Entry].self, data: Data(hosts.utf8))
            return Content(srd: srd, books: ContentDirectoryTests.books)
        } catch {
            fatalError("\(error)")
        }
    }()

    private static let entries = content.entries.values
        .filter { !$0.id.string.hasSuffix("host") }.sorted { $0.id.string < $1.id.string }

    private let content = Self.content

    @Test(arguments: parts)
    func everythingShows(part: Int) throws {
        for (index, entry) in Self.entries.enumerated() where index % Self.parts.count == part {
            for level in levels(entry) {
                guard let (character, sheet) = try character(with: entry, level: level) else {
                    continue
                }
                let problems = problems(entry, character, sheet)
                #expect(problems == [], "\(entry.id.string) at level \(level)")
            }
        }
    }

    private func problems(
        _ entry: Entry,
        _ character: PlayerCharacter,
        _ sheet: Sheet,
    ) -> [String] {
        var problems = ExpectedGrants(
            entry: entry,
            character: character,
            sheet: sheet,
            content: content,
        ).missing

        var spent = character
        for resource in sheet.resources { spent.resourcesUsed[resource.id] = resource.maximum }
        for slots in sheet.spellSlots {
            if slots.isPact {
                spent.pactSlotsUsed = 1
            } else {
                spent.spellSlotsUsed[slots.level] = 1
            }
        }
        let spentSheet = Sheet.derive(character: spent, content: content)
        problems += spent.hiddenState(sheet: spentSheet, content: content)
            .map { "hides \($0.kind.rawValue) \($0.id)" }

        // What those have is tried on its own, since they have so much.
        guard
            character.level == levels(entry).last,
            entry.details.kind != .characterClass,
            entry.details.kind != .subclass
        else { return problems }
        var off = character
        off.activeEffects = []
        var exerciser = SheetExerciser(character: off, content: content)
        exerciser.run(source: entry.id)
        return problems + exerciser.problems
    }

    private func levels(_ entry: Entry) -> [Int] {
        switch entry.details.kind {
        case .characterClass: [3, 20]
        // Slow, and the other books have hundreds.
        case .subclass: entry.id.string.hasPrefix("srd:") ? [3, 20] : [20]
        case .race, .subrace, .classFeature, .racialTrait: [entry.minimumLevel ?? 1, 20]
        case .background, .feat, .backgroundFeature, .weapon, .armor, .gear, .variant, .spell,
             .rule:
            [20]
        }
    }

    // MARK: - What depends on the rest of the character

    /// Those that `ExpectedGrants` can't find on the sheet make a difference to
    /// some character.
    @Test(arguments: parts)
    func everythingMatters(part: Int) throws {
        for (index, entry) in Self.entries.enumerated() where index % Self.parts.count == part {
            for dependent in DependentGrant.all(entry) {
                let matters = try matters(dependent, of: entry)
                #expect(matters, "\(entry.id.string): \(dependent.leveled.grant)")
            }
        }
    }

    private func matters(_ dependent: DependentGrant, of entry: Entry) throws -> Bool {
        let without = dependent.contentWithout(entry: entry, all: Array(content.entries.values))
        // A class's own bonuses need the class.
        let givers = [entry.id, Self.givers[entry.id]].compactMap { $0 }
        for giver in givers.compactMap({ content.entries[$0] }) {
            let base = try character(with: giver, level: 20, picks: dependent)
            guard var base = base?.character else { continue }
            // A subrace can have more of the same.
            if entry.details.kind == .race, dependent.options.isEmpty { base.answers = [:] }
            for outfit in Outfit.allCases {
                var character = base
                outfit.put(on: &character, entries: Self.entries)
                character.grants += try dependent.spells(Self.entries) + Self.usefulGrants()
                character.add(item: "srd:magic-item/ring-of-warmth", isAttuned: true)
                let sheet = Sheet.derive(character: character, content: content)
                let other = Sheet.derive(character: character, content: without)
                if try sheet.text != other.text { return true }
            }
        }
        return false
    }

    /// Every way to move, a spell attack, and a spell's save.
    private static func usefulGrants() throws -> [LeveledGrant] {
        let speeds = ["burrow", "climb", "fly", "swim"].map {
            #"{"type": "modifier", "stat": "speed.\#($0)", "operation": "atLeast", "amount": "5"}"#
        }
        let spells = ["fire-bolt", "sacred-flame"].map {
            #"{"type": "entry", "entry": "srd:spell/\#($0)"}"#
        }
        return try SheetWorld.grants((speeds + spells).joined(separator: ", "))
    }

    /// The class or subclass that gives each feature.
    private static let givers: [EntryID: EntryID] = {
        var givers: [EntryID: EntryID] = [:]
        for entry in entries {
            switch entry.details.kind {
            case .characterClass, .subclass: break
            default: continue
            }
            for leveled in entry.grants {
                if case .entry(let id) = leveled.grant { givers[id] = entry.id }
            }
        }
        return givers
    }()

    // MARK: - Characters

    /// Has the entry, with its choices made and its effects on. Nil if nothing
    /// can use it.
    private func character(
        with entry: Entry,
        level: Int,
        picks: DependentGrant? = nil,
    ) throws -> (character: PlayerCharacter, sheet: Sheet)? {
        var character = PlayerCharacter(name: "Test")
        let host = needsPactMagic(entry) ? "pact-host" : "host"
        let characterClass = picks?.classToTry(Self.entries) ?? EntryID(trusted: host)
        character.classes = [.init(id: characterClass, level: level)]
        for ability in Ability.allCases { character.baseAbilities[ability] = 14 }
        var subclass: EntryID?
        switch entry.details {
        case .characterClass: character.classes = [.init(id: entry.id, level: level)]
        case .subclass(let details):
            character.classes = [.init(id: details.characterClass, level: level)]
            subclass = entry.id
        case .race: character.race = entry.id
        case .subrace(let details):
            character.race = details.race
            subclass = entry.id
        case .background: character.background = entry.id
        case .classFeature, .racialTrait, .backgroundFeature, .feat, .spell:
            character.grants = try SheetWorld.grants(
                #"{"type": "entry", "entry": "\#(entry.id.string)"}"#,
            )
        case .weapon, .armor, .gear: character.add(item: entry.id.string, isAttuned: true)
        case .variant(let variant):
            let base = Self.entries.first { variant.bases.matches($0) }
            guard let base else { return nil }
            character.add(item: entry.id.string, base: base.id.string, isAttuned: true)
        case .rule:
            character.appliedEffects = entry.grants.compactMap {
                switch $0.grant {
                case .effect(let effect): PartReference(entry: entry.id, part: effect.id)
                default: nil
                }
            }
        }
        for _ in 0..<8 {
            let sheet = Sheet.derive(character: character, content: content)
            let effects = sheet.effects.filter { !$0.isActive }.map { $0.id }
            let choices = sheet.choices.filter {
                $0.answer.count < min($0.count, $0.options.count * $0.maximumEach)
                    && (!$0.isOptional || picks?.options[$0.id.path.last] != nil)
            }
            if effects.isEmpty, choices.isEmpty { return (character, sheet) }
            character.activeEffects += effects
            for choice in choices { answer(choice, with: subclass, picks, &character) }
        }
        return (character, Sheet.derive(character: character, content: content))
    }

    private func needsPactMagic(_ entry: Entry) -> Bool {
        entry.allGrants.contains { grant in
            switch grant {
            case .choice(let choice):
                switch choice.from {
                case .entries(let filter):
                    filter.kind == .classFeature && Self.entries.contains { other in
                        other.id != entry.id && filter.matches(other) && needsPactMagic(other)
                    }
                default: false
                }
            case .action(let action):
                action.spellSlot?.isPactOnly == true || action.regainsSlots?.isPactOnly == true
            case .spell(let spell): spell.spellSlot?.isPactOnly == true
            default: false
            }
        }
    }

    private func answer(
        _ choice: Sheet.Choice,
        with wanted: EntryID?,
        _ picks: DependentGrant?,
        _ character: inout PlayerCharacter,
    ) {
        let options = picks?.sorted(choice, content: content) ?? choice.options.map { $0.value }
        if let picked = picks?.options[choice.id.path.last] {
            character.answers[choice.id] = [picked.string]
            return
        }
        if let wanted, options.contains(wanted.string) {
            character.answers[choice.id] = [wanted.string]
            return
        }
        let new = choice.options.filter { $0.alsoFrom == nil && !choice.answer.contains($0.value) }
        let pool = choice.maximumEach > 1 ? options : choice.answer + new.map { $0.value }
        let all = pool.count >= choice.count ? pool : options
        character.answers[choice.id] = Array(all.prefix(choice.count))
    }
}

// MARK: -

/// Clothes and weapons, since some grants need them, or need not to have them.
private enum Outfit: CaseIterable {
    case none
    case armed
    case armored
    /// In armor that's too heavy, and bad at everything.
    case slow

    func put(on character: inout PlayerCharacter, entries: [Entry]) {
        switch self {
        case .none: break
        case .armed:
            // Not the magic ones.
            for entry in entries where entry.id.string.contains(":weapon/") {
                character.add(item: entry.id.string)
            }
            character.baseAbilities[.str] = 10
            character.baseAbilities[.dex] = 10
        case .armored: character.add(item: "srd:armor/leather-armor")
        case .slow:
            character.add(item: "srd:armor/plate-armor")
            character.race = character.race ?? EntryID(trusted: "srd:race/dwarf")
            for ability in Ability.allCases { character.baseAbilities[ability] = 8 }
        }
    }
}

// MARK: -

/// A grant that might change nothing on a sheet, depending on what else the
/// character has.
private struct DependentGrant {
    let leveled: LeveledGrant
    /// What the character has to pick for it to apply.
    var options: [PartReference?: PartID] = [:]
    /// The entry's grants with this one doing nothing.
    var grantsWithout: [LeveledGrant]

    static func all(_ entry: Entry) -> [DependentGrant] {
        all(entry.grants, entry: entry.id)
    }

    private static func all(_ grants: [LeveledGrant], entry: EntryID) -> [DependentGrant] {
        grants.enumerated().flatMap { index, leveled -> [DependentGrant] in
            func replacing(_ grant: Grant) -> [LeveledGrant] {
                var grants = grants
                grants[index].grant = grant
                return grants
            }
            switch leveled.grant {
            case .effect(let effect):
                guard !effect.isForOthers else { return [] }
                return all(effect.grants, entry: entry).map { inner in
                    var inner = inner
                    var effect = effect
                    effect.grants = inner.grantsWithout
                    inner.grantsWithout = replacing(.effect(effect))
                    return inner
                }
            case .choice(let choice):
                guard case .options(let options) = choice.from else { return [] }
                return options.indices.flatMap { option in
                    all(options[option].grants, entry: entry).map { inner in
                        var inner = inner
                        var choice = choice
                        var options = options
                        options[option].grants = inner.grantsWithout
                        choice.from = .options(options)
                        inner.grantsWithout = replacing(.choice(choice))
                        let key = PartReference(entry: entry, part: choice.id)
                        inner.options[key] = options[option].id
                        return inner
                    }
                }
            default:
                guard isDependent(leveled), let nothing else { return [] }
                return [DependentGrant(leveled: leveled, grantsWithout: replacing(nothing))]
            }
        }
    }

    /// A minimum that everything meets.
    private static let nothing = try? SheetWorld.grants("""
    {"type": "modifier", "stat": "armorClass", "operation": "atLeast", "amount": "0"}
    """)[0].grant

    private static func isDependent(_ leveled: LeveledGrant) -> Bool {
        guard leveled.classUse != .additional else { return false }
        return switch leveled.grant {
        case .spellList, .spellBonus, .hitDamage, .unarmedStrike, .weaponAbility, .modifier: true
        default: !leveled.conditions.isEmpty
        }
    }

    func contentWithout(entry: Entry, all entries: [Entry]) -> Content {
        var entry = entry
        entry.grants = grantsWithout
        var pack = ContentStore.srd
        pack.entries = entries.filter { $0.id != entry.id } + [entry]
        return Content(srd: pack)
    }

    /// For more spells on a list, someone who picks from it. For a bonus to some
    /// classes' spells, one of those.
    func classToTry(_ entries: [Entry]) -> EntryID? {
        if case .modifier(let modifier) = leveled.grant { return modifier.spellClasses.first }
        guard case .spellList(let list) = leveled.grant else { return nil }
        let features = entries.filter { entry in
            entry.allGrants.contains { grant in
                guard case .choice(let choice) = grant else { return false }
                guard case .entries(let filter) = choice.from else { return false }
                return filter.tags.contains(list.tag)
            }
        }.map { $0.id }
        return entries.first { entry in
            entry.details.kind == .characterClass && entry.grants.contains {
                guard case .entry(let id) = $0.grant else { return false }
                return features.contains(id)
            }
        }?.id
    }

    /// Whether the grant could be a bonus to it.
    private func isFor(_ spell: Entry) -> Bool {
        guard
            case .spellBonus(let bonus) = leveled.grant,
            case .spell(let details) = spell.details
        else { return false }
        let types = spell.grants.flatMap { leveled -> [DamageType] in
            guard case .action(let action) = leveled.grant else { return [] }
            return action.damage.compactMap { $0.type }
        }
        return (bonus.spells.isEmpty || bonus.spells.contains(spell.id))
            && (bonus.schools.isEmpty || bonus.schools.contains(details.school))
            && (!bonus.isCantripOnly || details.level == 0)
            && (bonus.damage == nil || !types.isEmpty)
            && (bonus.damageTypes.isEmpty || types.contains { bonus.damageTypes.contains($0) })
    }

    /// Something to cast that it's for.
    func spells(_ entries: [Entry]) -> [LeveledGrant] {
        let spell = entries.first { isFor($0) }
        return spell.flatMap {
            try? SheetWorld.grants(#"{"type": "entry", "entry": "\#($0.id.string)"}"#)
        } ?? []
    }

    /// The choice's options, starting with spells that it's for.
    func sorted(_ choice: Sheet.Choice, content: Content) -> [String] {
        let values = choice.options.map { $0.value }
        guard case .spellBonus = leveled.grant else { return values }
        let matching = values.filter { value in
            (try? EntryID(string: value)).flatMap { content.entries[$0] }.map { isFor($0) } ?? false
        }
        return matching + values.filter { !matching.contains($0) }
    }
}

// MARK: -

/// Goes through an entry's grants separately from `ActiveGrants`, to find those
/// that the sheet should show and doesn't.
private struct ExpectedGrants {
    let entry: Entry
    let character: PlayerCharacter
    let sheet: Sheet
    let content: Content

    var missing: [String] {
        entry.grants.flatMap { missing($0) }
    }

    private func missing(_ leveled: LeveledGrant) -> [String] {
        // Everything here has as many levels in its class as in total.
        guard leveled.level ?? 0 <= character.level, leveled.classUse != .additional else {
            return []
        }
        var missing: [String] = []
        if !isShown(leveled) { missing.append("doesn't show \(leveled.grant)") }
        switch leveled.grant {
        case .effect(let effect) where !effect.isForOthers || entry.details.kind == .rule:
            missing += effect.grants.flatMap { self.missing($0) }
        case .choice(let choice):
            guard case .options(let options) = choice.from else { break }
            let picked = sheet.choices.first { self.isOwn($0, choice.id) }?.answer ?? []
            for option in options where picked.contains(option.id.string) {
                missing += option.grants.flatMap { self.missing($0) }
            }
        default: break
        }
        return missing
    }

    private func isOwn(_ choice: Sheet.Choice, _ id: PartID) -> Bool {
        choice.id.path.last == PartReference(entry: entry.id, part: id)
    }

    private func isShown(_ leveled: LeveledGrant) -> Bool {
        // `everythingMatters` checks these.
        guard leveled.conditions.isEmpty else { return true }
        switch leveled.grant {
        case .modifier(let modifier): return shows(modifier)
        case .abilityIncrease(let increase):
            return sheet.choices.contains { isOwn($0, increase.id) }
        case .proficiency(let proficiency): return shows(proficiency)
        case .expertise(let proficiency):
            return sheet.skills.contains { proficiency == .skill($0.id) && $0.isExpert }
                || sheet.proficiencies.tools.contains("\(proficiency.name) (Expertise)")
                || sheet.warnings.contains { $0.contains("Expertise in \(proficiency.name)") }
        case .resistance(let type): return sheet.resistances.contains(type)
        case .immunity(let type): return sheet.immunities.contains(type)
        case .conditionImmunity(let condition):
            return sheet.conditionImmunities.contains(condition.name)
        case .rollMode, .rollBonus, .rollMinimum:
            return notes.contains { $0.hasSuffix("(\(entry.name))") }
        case .resource(let resource):
            let id = resource.pool.map { PartReference(entry: nil, part: $0.key) }
                ?? PartReference(entry: entry.id, part: resource.id)
            return sheet.resources.contains { $0.id == id }
        case .action(let action):
            let id = PartReference(entry: entry.id, part: action.id)
            return (sheet.actions + sheet.spells.flatMap { $0.castings.flatMap { $0.actions } })
                .contains { $0.id == id }
        case .effect(let effect):
            let id = PartReference(entry: entry.id, part: effect.id)
            return effect.isForOthers != sheet.effects.contains { $0.id == id && $0.isActive }
                || entry.details.kind == .rule
        case .spell(let spell):
            let id = PartReference(entry: entry.id, part: spell.id).string
            return sheet.spells.contains {
                $0.id == spell.spell && $0.castings.contains { $0.id.hasPrefix(id) }
            }
        case .infusion: return sheet.infusions.contains { $0.id == entry.id }
        case .entry(let id):
            return sheet.features.contains { $0.id == id || content.entries[$0.id]?.replaces.contains(id) == true }
                || sheet.spells.contains { $0.id == id }
        case .choice(let choice):
            // There's nothing to pick from one ability.
            let isPicked = switch choice.from {
            case .spellcastingAbility(let abilities): abilities.count == 1
            default: false
            }
            return isPicked || choice.isOptional || sheet.choices.contains { isOwn($0, choice.id) }
        case .prose: return sheet.prose[entry.id] != nil
        // `everythingMatters` checks these.
        case .spellList, .spellBonus, .hitDamage, .unarmedStrike, .weaponAbility: return true
        }
    }

    private var notes: [String] {
        let modes = [sheet.initiativeMode] + sheet.abilities.flatMap { [$0.checkMode, $0.saveMode] }
            + sheet.skills.map { $0.mode } + sheet.attacks.map { $0.mode }
        return modes.flatMap { $0.notes }
    }

    private func shows(_ proficiency: Proficiency) -> Bool {
        let name = proficiency.name
        return switch proficiency {
        case .savingThrow(let ability):
            sheet.abilities.contains { $0.id == ability && $0.isSaveProficient }
        case .skill(let skill): sheet.skills.contains { $0.id == skill && $0.isProficient }
        case .weapon, .martialWeapons, .namedWeapon: sheet.proficiencies.weapons.contains(name)
        case .armor: sheet.proficiencies.armor.contains(name)
        case .tool:
            sheet.proficiencies.tools.contains { $0 == name || $0 == "\(name) (Expertise)" }
        case .language: sheet.proficiencies.languages.contains(name)
        }
    }

    /// Only for plain amounts that are added, since others might not matter.
    private func shows(_ modifier: Modifier) -> Bool {
        guard
            modifier.operation == .add,
            modifier.maximum == nil,
            let amount = Int(modifier.amount.string),
            amount != 0,
            let values = values(modifier.stat)
        else { return true }
        return values.contains { $0.parts.contains { $0.label == entry.name } }
    }

    /// Nil for those that the sheet only has the total of.
    private func values(_ stat: Stat) -> [Sheet.Value]? {
        switch stat {
        case .armorClass, .armorClassBase: [sheet.armorClass]
        case .hitPointMaximum: [sheet.hitPoints.maximum]
        case .initiative: [sheet.initiative]
        case .infusedItems: [sheet.maximumInfusedItems]
        case .speed(let movement):
            [sheet.speed].filter { _ in movement == .walk }
                + sheet.otherSpeeds.filter { $0.id == movement }.map { $0.feet }
        case .sense(let sense): sheet.senses.filter { $0.id == sense }.map { $0.feet }
        case .abilityScore(let ability):
            sheet.abilities.filter { $0.id == ability }.map { $0.score }
        case .savingThrow(let ability):
            sheet.abilities.filter { ability == nil || $0.id == ability }.map { $0.save }
        case .abilityCheck(let ability):
            sheet.abilities.filter { ability == nil || $0.id == ability }.map { $0.check }
        case .skill(let skill): sheet.skills.filter { $0.id == skill }.map { $0.bonus }
        case .unarmedAttack: sheet.attacks.filter { $0.entry == nil }.map { $0.toHit }
        case .weaponAttack, .weaponDamage, .unarmedDamage, .spellAttack, .spellSaveDC,
             .untrainedChecks, .attacksPerAction, .criticalRange, .attunements:
            nil
        }
    }
}
