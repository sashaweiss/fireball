import Foundation

/// An amount that can depend on the character and dice, such as
/// `1d10 + classLevel` or `max(1, mod(cha))`.
struct Formula: StringCodable {
    indirect enum Expression: Hashable, Sendable {
        case constant(Int)
        case dice(count: Int, sides: Int)
        case variable(Variable)
        case abilityModifier(Ability)
        case speed(Movement)
        case scaling(PartReference)
        case sum([Expression])
        case negative(Expression)
        case product(Int, Expression)
        case maximum([Expression])
        /// Rounded down.
        case half(Expression)
    }

    enum Variable: String, CaseIterable, Sendable {
        /// The character's proficiency bonus.
        case prof
        /// The character's level.
        case level
        /// The level in the class this entry came from, or the character's
        /// level if it didn't come from one.
        case classLevel
        /// The modifier of the ability this entry's spells are cast with.
        case spellMod
        case spellDC
        /// The character's walking speed.
        case speed
        /// How many items the character is attuned to.
        case attunedItems
    }

    /// As written, so that saving an entry doesn't reformat it.
    let string: String
    let expression: Expression

    init(string: String) throws {
        self.string = string
        var parser = FormulaParser(string)
        expression = try parser.parse()
    }

    /// Only scaling values refer to entries.
    func replacing(_ ids: [EntryID: EntryID]) throws -> Formula {
        try Formula(string: string.replacing(#/(scale\s*\(\s*)([^()#\s]+)#/#) { match in
            let id = EntryID(trusted: String(match.output.2))
            return "\(match.output.1)\(id.replacing(ids).string)#"
        })
    }

    /// The parts that aren't made of other parts.
    var leaves: [Expression] {
        Self.leaves(expression, isInFunction: false).map { $0.leaf }
    }

    /// The parts inside `max()` and `half()`.
    var leavesInFunctions: [Expression] {
        Self.leaves(expression, isInFunction: false).filter { $0.isInFunction }.map { $0.leaf }
    }

    private static func leaves(
        _ expression: Expression,
        isInFunction: Bool,
    ) -> [(leaf: Expression, isInFunction: Bool)] {
        switch expression {
        case .constant, .dice, .variable, .abilityModifier, .speed, .scaling:
            [(expression, isInFunction)]
        case .sum(let parts):
            parts.flatMap { leaves($0, isInFunction: isInFunction) }
        case .maximum(let parts):
            parts.flatMap { leaves($0, isInFunction: true) }
        case .half(let part):
            leaves(part, isInFunction: true)
        case .negative(let part), .product(_, let part):
            leaves(part, isInFunction: isInFunction)
        }
    }
}

/// sum = term (("+" | "-") term)*, term = [integer "*"] value
private struct FormulaParser {
    private let source: String
    private var rest: Substring
    private var depth = 0

    init(_ source: String) {
        self.source = source
        rest = source[...]
    }

    mutating func parse() throws -> Formula.Expression {
        let expression = try sum()
        guard rest.isEmpty else { throw error("unexpected '\(rest)'") }
        return expression
    }

    private mutating func sum() throws -> Formula.Expression {
        var terms = [skip("-") ? .negative(try term()) : try term()]
        while true {
            if skip("+") {
                terms.append(try term())
            } else if skip("-") {
                terms.append(.negative(try term()))
            } else {
                return terms.count == 1 ? terms[0] : .sum(terms)
            }
        }
    }

    private mutating func term() throws -> Formula.Expression {
        let value = try value()
        guard skip("*") else { return value }
        guard case .constant(let factor) = value else {
            throw error("only a whole number can come before '*'")
        }
        return .product(factor, try self.value())
    }

    private mutating func value() throws -> Formula.Expression {
        let word = take { $0.isASCII && ($0.isLetter || $0.isNumber) }
        if let constant = Int(word) {
            guard constant <= 1_000_000 else { throw error("\(word) is too large") }
            return .constant(constant)
        }
        // On its own, it's the walking speed.
        if word == "speed", rest.first == "(" {
            let name = try argument()
            guard let movement = Movement(rawValue: name) else {
                throw error("unknown speed '\(name)'")
            }
            return .speed(movement)
        }
        if let variable = Formula.Variable(rawValue: word) { return .variable(variable) }
        if let dice = dice(word) { return dice }
        switch word {
        case "mod":
            let name = try argument()
            guard let ability = Ability(rawValue: name) else {
                throw error("unknown ability '\(name)'")
            }
            return .abilityModifier(ability)
        case "scale":
            return .scaling(try PartReference(string: argument()))
        case "max":
            guard skip("(") else { throw error("expected '(' after 'max'") }
            depth += 1
            guard depth <= 10 else { throw error("too many nested parentheses") }
            var parts = [try sum()]
            while skip(",") { parts.append(try sum()) }
            guard skip(")") else { throw error("missing ')'") }
            depth -= 1
            return .maximum(parts)
        case "half":
            guard skip("(") else { throw error("expected '(' after 'half'") }
            depth += 1
            guard depth <= 10 else { throw error("too many nested parentheses") }
            let part = try sum()
            guard skip(")") else { throw error("missing ')'") }
            depth -= 1
            return .half(part)
        case "":
            throw error(rest.isEmpty ? "unexpected end" : "unexpected '\(rest)'")
        default:
            throw error("unknown name '\(word)'")
        }
    }

    private func dice(_ word: String) -> Formula.Expression? {
        let parts = word.split(separator: "d", omittingEmptySubsequences: false)
        guard
            parts.count == 2,
            let count = Int(parts[0]),
            (1...1000).contains(count),
            let sides = Int(parts[1]),
            (1...1000).contains(sides)
        else {
            return nil
        }
        return .dice(count: count, sides: sides)
    }

    private mutating func argument() throws -> String {
        guard skip("(") else { throw error("expected '('") }
        let argument = take { $0 != ")" }
        guard skip(")") else { throw error("missing ')'") }
        return argument.trimmingCharacters(in: .whitespaces)
    }

    private mutating func take(while matches: (Character) -> Bool) -> String {
        rest = rest.drop { $0 == " " }
        let taken = rest.prefix(while: matches)
        rest = rest.dropFirst(taken.count).drop { $0 == " " }
        return String(taken)
    }

    private mutating func skip(_ character: Character) -> Bool {
        rest = rest.drop { $0 == " " }
        guard rest.first == character else { return false }
        rest = rest.dropFirst().drop { $0 == " " }
        return true
    }

    private func error(_ message: String) -> ParseError {
        ParseError("invalid formula '\(source)': \(message)")
    }
}
