/// The spell slots of a character's classes.
struct SpellSlots {
    /// How many slots there are of each level, from the first.
    var slots: [Int] = []
    var pactCount = 0
    var pactLevel = 0

    init(classes: [(slots: Spellcasting.Slots, level: Int)]) {
        var casterLevel = 0
        for (slots, level) in classes {
            switch slots {
            case .full: casterLevel += level
            case .half: casterLevel += (level + 1) / 2
            // Alone, this class rounds up, but doesn't start until level 3.
            case .third: casterLevel += classes.count == 1 && level >= 3 ? (level + 2) / 3 : level / 3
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
