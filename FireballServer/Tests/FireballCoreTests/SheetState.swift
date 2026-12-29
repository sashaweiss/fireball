import Foundation
@testable import FireballCore

/// Something saved with a character that should be on their sheet.
struct SavedState: Hashable, Sendable {
    enum Kind: String, Sendable {
        case effect
        case effectFromOthers
        case usesSpent
        case slotsSpent
        case hitDiceSpent
        case pick
        case item
    }

    let kind: Kind
    let id: String
}

extension PlayerCharacter {
    /// What's on, spent, picked, or carried that neither the sheet nor its
    /// warnings mention.
    func hiddenState(sheet: Sheet, content: Content) -> [SavedState] {
        var hidden: [SavedState] = []
        func check(_ kind: SavedState.Kind, _ id: String, entry: EntryID? = nil, isShown: Bool) {
            let isInWarning = sheet.warnings.contains { warning in
                // Others mention names too, such as armor without proficiency.
                guard let entry else { return false }
                let name = content.name(id: entry)
                let isMissing = entry != ActiveGrants.ownID && content.entries[entry] == nil
                return kind == .pick && warning.hasPrefix("\(name): ")
                    || isMissing && sheet.isMissingContent && warning.contains(name)
            }
            if !isShown, !isInWarning { hidden.append(SavedState(kind: kind, id: id)) }
        }
        for id in activeEffects {
            let isShown = sheet.effects.contains { $0.id == id && $0.isActive }
            check(.effect, id.string, entry: id.entry, isShown: isShown)
        }
        for id in appliedEffects ?? [] {
            let isShown = sheet.effects.contains { $0.id == id && $0.isActive }
            check(.effectFromOthers, id.string, entry: id.entry, isShown: isShown)
        }
        for (id, used) in resourcesUsed where used > 0 {
            let isShown = sheet.resources.contains {
                $0.id == id && $0.used == min(used, $0.maximum)
            }
            check(.usesSpent, id.string, entry: id.entry, isShown: isShown)
        }
        for (level, used) in spellSlotsUsed where used > 0 {
            let isShown = sheet.spellSlots.contains {
                !$0.isPact && $0.level == level && $0.used == min(used, $0.maximum)
            }
            check(.slotsSpent, "slot-\(level)", isShown: isShown)
        }
        if pactSlotsUsed > 0 {
            let isShown = sheet.spellSlots.contains { $0.isPact && $0.used > 0 }
            check(.slotsSpent, "pact", isShown: isShown)
        }
        for (id, used) in hitDiceUsed where used > 0 {
            let isShown = sheet.classes.contains { $0.id == id && $0.hitDiceUsed > 0 }
            check(.hitDiceSpent, id.string, entry: id, isShown: isShown)
        }
        for (key, answer) in answers {
            let choice = sheet.choices.first { $0.id == key }
            let shown = (choice?.answer ?? []) + (choice?.unusedPicks ?? [])
            let isShown = answer.allSatisfy { shown.contains($0) }
            check(.pick, key.string, entry: key.path.last?.entry, isShown: isShown)
        }
        for item in inventory {
            check(.item, item.item?.string ?? item.id.uuidString, isShown: sheet.inventory.contains {
                $0.id == item.id && $0.isEquipped == item.isEquipped
                    && $0.isAttuned == item.isAttuned
            })
        }
        return hidden.sorted { ($0.kind.rawValue, $0.id) < ($1.kind.rawValue, $1.id) }
    }

    mutating func remove(_ states: [SavedState]) {
        for state in states {
            switch state.kind {
            case .effect: activeEffects.removeAll { $0.string == state.id }
            case .effectFromOthers: appliedEffects?.removeAll { $0.string == state.id }
            case .usesSpent: resourcesUsed = resourcesUsed.filter { $0.key.string != state.id }
            case .slotsSpent:
                if state.id == "pact" { pactSlotsUsed = 0 }
                spellSlotsUsed = spellSlotsUsed.filter { "slot-\($0.key)" != state.id }
            case .hitDiceSpent: hitDiceUsed = hitDiceUsed.filter { $0.key.string != state.id }
            case .pick: answers = answers.filter { $0.key.string != state.id }
            case .item: inventory.removeAll { ($0.item?.string ?? $0.id.uuidString) == state.id }
            }
        }
    }
}

// MARK: -

/// Does everything the sheet offers, one thing at a time, and undoes it.
struct SheetExerciser {
    let content: Content
    let start: PlayerCharacter
    private let startSheet: Sheet
    private let hiddenAtStart: [SavedState]
    private(set) var problems: [String] = []
    /// How many things it did.
    private(set) var count = 0

    init(character: PlayerCharacter, content: Content) {
        self.content = content
        start = character
        startSheet = Sheet.derive(character: character, content: content)
        hiddenAtStart = character.hiddenState(sheet: startSheet, content: content)
    }

    /// Tries everything, or only what comes from one entry.
    mutating func run(source: EntryID? = nil) {
        func isIncluded(_ id: EntryID?) -> Bool { source == nil || source == id }
        let sheet = startSheet
        for effect in sheet.effects where isIncluded(effect.source.id) && !effect.isActive {
            toggle(effect)
        }
        for resource in sheet.resources
            where resource.maximum > 0 && resource.sources.contains(where: { isIncluded($0.id) })
        {
            spend(resource)
        }
        if source == nil { for slots in sheet.spellSlots { spend(slots) } }
        for action in sheet.actions where isIncluded(action.source.id) { use(action) }
        for spell in sheet.spells {
            if spell.castings.isEmpty { problems.append("\(spell.name) can't be cast") }
            for (index, casting) in spell.castings.enumerated() {
                let owner = casting.id.split(separator: "#").first.map {
                    EntryID(trusted: String($0))
                }
                guard isIncluded(spell.id) || isIncluded(owner) else { continue }
                // The slots in between are the same.
                let isBetween = (1..<max(1, spell.castings.count - 1)).contains(index)
                if casting.slot == nil || !isBetween { cast(spell, casting) }
            }
        }
    }

    private func sheet(_ character: PlayerCharacter) -> Sheet {
        Sheet.derive(character: character, content: content)
    }

    /// Makes the changes, then checks that everything saved shows and can be
    /// put back from the sheet.
    private mutating func attempt(
        _ name: String,
        _ changes: [CharacterChange],
        from character: PlayerCharacter? = nil,
        check: (Sheet) -> Bool = { _ in true },
    ) {
        count += 1
        var character = character ?? start
        do {
            for change in changes { try change.apply(to: &character, content: content) }
        } catch {
            problems.append("\(name) failed: \(error)")
            return
        }
        let after = sheet(character)
        if !check(after) { problems.append("\(name) didn't show") }
        for hidden in character.hiddenState(sheet: after, content: content)
            where !hiddenAtStart.contains(hidden)
        {
            problems.append("\(name) hid \(hidden.kind.rawValue) \(hidden.id)")
        }
        undo(name, character)
    }

    private mutating func undo(_ name: String, _ changed: PlayerCharacter) {
        var character = changed
        do {
            // One effect can lead to others, which go away with it.
            for _ in 0..<50 {
                let effect = sheet(character).effects.last { effect in
                    effect.isActive && !start.activeEffects.contains(effect.id)
                        && start.appliedEffects?.contains(effect.id) != true
                }
                guard let effect else { break }
                let off = CharacterChange.setEffect(.init(effect: effect.id, isActive: false))
                try off.apply(to: &character, content: content)
            }
            let sheet = sheet(character)
            for resource in sheet.resources where resource.used > 0 {
                let used = start.resourcesUsed[resource.id] ?? 0
                try CharacterChange.setResource(.init(resource: resource.id, used: used))
                    .apply(to: &character, content: content)
            }
            for slots in sheet.spellSlots where slots.used > 0 {
                try CharacterChange.setSpellSlots(
                    .init(level: slots.level, isPact: slots.isPact, used: 0),
                ).apply(to: &character, content: content)
            }
        } catch {
            problems.append("\(name) can't be undone: \(error)")
            return
        }
        // Healing and used up items are on the sheet, and changed there.
        character.damageTaken = start.damageTaken
        character.temporaryHitPoints = start.temporaryHitPoints
        character.inventory = start.inventory
        if character != start { problems.append("\(name) left something behind") }
    }

    // MARK: - What the sheet offers

    private mutating func toggle(_ effect: Sheet.Effect) {
        let on = CharacterChange.setEffect(.init(effect: effect.id, isActive: true))
        attempt("effect \(effect.id.string)", [on]) { sheet in
            sheet.effects.contains { $0.id == effect.id && $0.isActive }
        }
    }

    private mutating func spend(_ resource: Sheet.Resource) {
        let all = CharacterChange.setResource(.init(resource: resource.id, used: resource.maximum))
        attempt("uses \(resource.id.string)", [all]) { sheet in
            sheet.resources.contains { $0.id == resource.id && $0.used == resource.maximum }
        }
    }

    private mutating func spend(_ slots: Sheet.SpellSlots) {
        let all = CharacterChange.setSpellSlots(
            .init(level: slots.level, isPact: slots.isPact, used: slots.maximum),
        )
        attempt("slots \(slots.id)", [all]) { sheet in
            sheet.spellSlots.contains { $0.id == slots.id && $0.used == slots.maximum }
        }
    }

    private mutating func use(_ action: Sheet.Action) {
        // It might spend something from a feature that isn't here.
        guard !action.costs.contains(where: { $0.isMissing }) else { return }
        let name = "action \(action.id.string)"
        var character = start
        var regained: [String: Int]?
        if let gain = action.regainsSlots {
            let slots = startSheet.spellSlots.first {
                $0.level <= gain.maximumLevel && ($0.isPact || !gain.isPactOnly)
                    && $0.level <= gain.totalLevels ?? 9
            }
            guard let slots else { return }
            if slots.isPact {
                character.pactSlotsUsed = 1
            } else {
                character.spellSlotsUsed[slots.level] = 1
            }
            regained = [slots.id: 1]
        }
        let slot = action.slots.first { $0.isAvailable }
        guard action.isAvailable else {
            // Some amounts are 0 without the right class.
            let isEmpty = action.costs.contains { cost in
                startSheet.resources.contains { $0.id == cost.resource && $0.maximum < cost.amount }
            }
            if !isEmpty { problems.append("\(name) isn't available") }
            return
        }
        let use = CharacterChange.use(.init(
            action: action.id,
            healing: action.healing == nil ? nil : 1,
            amount: action.costs.compactMap { $0.maximumAmount }.first,
            slot: slot?.id,
            regained: regained,
        ))
        attempt(name, [use], from: character) { sheet in
            guard let effect = action.effect else { return true }
            return sheet.effects.contains { $0.id == effect && $0.isActive }
        }
    }

    private mutating func cast(_ spell: Sheet.Spell, _ casting: Sheet.Spell.Casting) {
        guard !casting.costs.contains(where: { $0.isMissing }) else { return }
        let name = "spell \(spell.id.string) with \(casting.id)"
        guard casting.isAvailable else {
            let isEmpty = casting.costs.contains { cost in
                startSheet.resources.contains { $0.id == cost.resource && $0.maximum < cost.amount }
            }
            if !isEmpty { problems.append("\(name) isn't available") }
            return
        }
        let healing = casting.actions.contains { $0.healing != nil } ? 1 : nil
        let cast = CharacterChange.cast(
            .init(spell: spell.id, casting: casting.id, healing: healing),
        )
        attempt(name, [cast]) { sheet in
            // Several are alternatives, for the player to turn on.
            let effects = Set(casting.actions.compactMap { $0.effect })
            return effects.allSatisfy { effect in
                sheet.effects.contains { $0.id == effect && $0.isActive == (effects.count == 1) }
            }
        }
    }
}
