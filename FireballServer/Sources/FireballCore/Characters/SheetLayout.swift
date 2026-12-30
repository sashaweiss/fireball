/// Where the player put the sheet's blocks: those in each column, from the top.
/// The site puts any that aren't listed at the end of their usual columns.
struct SheetLayout: Codable, Equatable, Sendable {
    enum Block: StringCodable {
        enum Name: String, Sendable {
            case abilities
            case skills
            case proficiencies
            case effects
            case attacks
            case actions
            case resources
            case spells
            case modifiers
            case features
            case inventory
            case notes
        }

        case known(Name)
        /// From another version of Fireball. Kept in the file, but not shown.
        case unknown(String)

        init(string: String) {
            self = Name(rawValue: string).map { .known($0) } ?? .unknown(string)
        }

        var string: String {
            switch self {
            case .known(let name): name.rawValue
            case .unknown(let string): string
            }
        }
    }

    let left: [Block]
    let middle: [Block]
    let right: [Block]
}
