/// The spell slots of a character's classes.
struct SpellSlots {
    /// How many slots there are of each level, from the first.
    var slots: [Int] = []
    var pactCount = 0
    var pactLevel = 0

    init(classes: [(slots: Spellcasting.Slots, level: Int)]) {
        // Alone, a class rounds up. Together, they round down.
        let isAlone = classes.count { Self.hasStarted($0.slots, level: $0.level) } == 1
        var casterLevel = 0
        for (slots, level) in classes {
            switch slots {
            case .full: casterLevel += level
            case .half: casterLevel += level < 2 ? 0 : isAlone ? (level + 1) / 2 : level / 2
            case .halfRoundedUp: casterLevel += (level + 1) / 2
            case .third: casterLevel += level < 3 ? 0 : isAlone ? (level + 2) / 3 : level / 3
            case .pact:
                pactLevel = min(5, (level + 1) / 2)
                pactCount = switch level {
                case ...0: 0
                case 1: 1
                case 2...10: 2
                case 11...16: 3
                default: 4
                }
            }
        }
        slots = Self.table[min(casterLevel, 20)]
    }

    /// Whether a class at this level has slots that add up with others'.
    private static func hasStarted(_ slots: Spellcasting.Slots, level: Int) -> Bool {
        switch slots {
        case .full, .halfRoundedUp: true
        case .half: level >= 2
        case .third: level >= 3
        case .pact: false
        }
    }

    /// By level, for a class with all the slots there are.
    private static let table: [[Int]] = [
        [],
        [2],
        [3],
        [4, 2],
        [4, 3],
        [4, 3, 2],
        [4, 3, 3],
        [4, 3, 3, 1],
        [4, 3, 3, 2],
        [4, 3, 3, 3, 1],
        [4, 3, 3, 3, 2],
        [4, 3, 3, 3, 2, 1],
        [4, 3, 3, 3, 2, 1],
        [4, 3, 3, 3, 2, 1, 1],
        [4, 3, 3, 3, 2, 1, 1],
        [4, 3, 3, 3, 2, 1, 1, 1],
        [4, 3, 3, 3, 2, 1, 1, 1],
        [4, 3, 3, 3, 2, 1, 1, 1, 1],
        [4, 3, 3, 3, 3, 1, 1, 1, 1],
        [4, 3, 3, 3, 3, 2, 1, 1, 1],
        [4, 3, 3, 3, 3, 2, 2, 1, 1],
    ]
}
