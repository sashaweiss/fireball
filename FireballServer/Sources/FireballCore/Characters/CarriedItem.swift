import Foundation

/// An inventory item's rules. A variant, such as Flame Tongue, is combined with
/// the item it's a version of.
struct CarriedItem {
    let item: PlayerCharacter.InventoryItem
    let entry: Entry
    let name: String
    /// A weapon or armor, even if the entry is a variant.
    let details: Details
    /// The ordinary item, for proficiency.
    let baseID: EntryID
    /// Whether the magic works.
    let isActive: Bool
    /// Added to the magic bonus in `details`.
    let extraMagicBonus: Formula?

    /// Nil if the content is missing, or the item is only text.
    init?(item: PlayerCharacter.InventoryItem, content: Content) {
        guard let id = item.item, let entry = content.entries[id] else { return nil }
        self.item = item
        self.entry = entry
        isActive = entry.details.item?.requiresAttunement != true || item.isAttuned
        guard
            case .variant(let variant) = entry.details,
            let id = item.base,
            let base = content.entries[id],
            variant.bases.matches(base)
        else {
            name = entry.name
            details = entry.details
            baseID = id
            extraMagicBonus = nil
            return
        }
        name = "\(entry.name) (\(base.name))"
        baseID = id
        extraMagicBonus = variant.extraMagicBonus
        var item = variant.item
        item.weight = item.weight ?? base.details.item?.weight
        switch base.details {
        case .weapon(var weapon):
            weapon.item = item
            weapon.magicBonus = variant.magicBonus
            if isActive { weapon.properties.removeAll { $0 == variant.removedProperty } }
            details = .weapon(weapon)
        case .armor(var armor):
            armor.item = item
            armor.magicBonus = variant.magicBonus
            details = .armor(armor)
        case .gear:
            details = .gear(item)
        default:
            details = entry.details
        }
    }

    /// Whether equipping it does anything.
    var worksWhenEquipped: Bool {
        switch details {
        case .weapon, .armor: return true
        default: break
        }
        return entry.details.item?.requiresAttunement == true || entry.grants.contains {
            // These work from the pack.
            switch $0.grant {
            case .action(let action): !action.consumesItem
            case .effect, .prose: false
            default: true
            }
        }
    }
}
