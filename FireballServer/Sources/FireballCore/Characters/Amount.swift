import Foundation

/// A formula's value for a character: dice to roll, plus a number. Written as
/// `2d6 + 3`.
struct Amount: Encodable, Equatable, Sendable {
    struct Dice: Equatable, Sendable {
        /// Negative to subtract the roll.
        var count: Int
        let sides: Int
    }

    /// Keeps extreme homebrew from overflowing.
    private static let limits = -1_000_000_000...1_000_000_000

    var dice: [Dice] = []
    var bonus = 0

    private static func clamp(_ number: Int) -> Int {
        min(max(number, limits.lowerBound), limits.upperBound)
    }

    static func +(left: Amount, right: Amount) -> Amount {
        var sum = left
        sum.bonus = clamp(left.bonus + right.bonus)
        for dice in right.dice {
            if let index = sum.dice.firstIndex(where: { $0.sides == dice.sides }) {
                sum.dice[index].count = clamp(sum.dice[index].count + dice.count)
            } else {
                sum.dice.append(dice)
            }
        }
        sum.dice.removeAll { $0.count == 0 }
        return sum
    }

    static func *(factor: Int, amount: Amount) -> Amount {
        guard factor != 0 else { return Amount() }
        return Amount(
            dice: amount.dice.map { Dice(count: clamp(factor * $0.count), sides: $0.sides) },
            bonus: clamp(factor * amount.bonus),
        )
    }

    var average: Double {
        dice.reduce(Double(bonus)) { $0 + Double($1.count) * Double($1.sides + 1) / 2 }
    }

    func roll() -> Int {
        dice.reduce(bonus) { total, dice in
            // Far more dice than the rules ever use.
            let count = min(abs(dice.count), 1000)
            let sum = (0..<count).reduce(0) { sum, _ in sum + Int.random(in: 1...dice.sides) }
            return total + (dice.count < 0 ? -sum : sum)
        }
    }

    var string: String {
        var terms = dice.map { (isNegative: $0.count < 0, text: "\(abs($0.count))d\($0.sides)") }
        if bonus != 0 || terms.isEmpty {
            terms.append((isNegative: bonus < 0, text: "\(abs(bonus))"))
        }
        return terms.enumerated().map { index, term in
            if index == 0 { return term.isNegative ? "-\(term.text)" : term.text }
            return " \(term.isNegative ? "-" : "+") \(term.text)"
        }.joined()
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}

/// What a formula's names stand for.
struct FormulaContext {
    var abilityModifiers: [Ability: Int]
    var proficiencyBonus: Int
    var level: Int
    var classLevel: Int
    var spellModifier: Int
    var spellSaveDC: Int
    var speeds: [Movement: Int]
    var attunedItems: Int
    /// The value of a scaling, or zero if there's none yet.
    var scaling: (PartReference) -> Amount
}

extension Formula {
    func evaluate(context: FormulaContext) -> Amount {
        Self.evaluate(expression, context: context)
    }

    private static func evaluate(_ expression: Expression, context: FormulaContext) -> Amount {
        switch expression {
        case .constant(let value):
            return Amount(bonus: value)
        case .dice(let count, let sides):
            return Amount(dice: [Amount.Dice(count: count, sides: sides)])
        case .variable(let variable):
            let value = switch variable {
            case .prof: context.proficiencyBonus
            case .level: context.level
            case .classLevel: context.classLevel
            case .spellMod: context.spellModifier
            case .spellDC: context.spellSaveDC
            case .speed: context.speeds[.walk] ?? 0
            case .attunedItems: context.attunedItems
            }
            return Amount(bonus: value)
        case .abilityModifier(let ability):
            return Amount(bonus: context.abilityModifiers[ability] ?? 0)
        case .speed(let movement):
            return Amount(bonus: context.speeds[movement] ?? 0)
        case .scaling(let reference):
            return context.scaling(reference)
        case .sum(let parts):
            return parts.reduce(Amount()) { $0 + evaluate($1, context: context) }
        case .negative(let part):
            return -1 * evaluate(part, context: context)
        case .product(let factor, let part):
            return factor * evaluate(part, context: context)
        case .maximum(let parts):
            // The validator only allows numbers here.
            return Amount(bonus: parts.map { evaluate($0, context: context).bonus }.max() ?? 0)
        case .half(let part):
            // An arithmetic shift rounds down, even below zero.
            return Amount(bonus: evaluate(part, context: context).bonus >> 1)
        }
    }
}
