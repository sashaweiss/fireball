import Foundation
import Testing
@testable import FireballCore

/// Checks the other books in `packs/`, which aren't in the repo, if they're
/// there.
struct ContentDirectoryTests {
    private static let files: [URL] = {
        let directory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("packs")
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
        )) ?? []
        return files
            .filter { $0.pathExtension == "json" && $0.lastPathComponent != "srd.json" }
    }()

    /// Empty if they aren't there.
    static let books = files.compactMap {
        try? StrictJSON.read(Pack.self, data: Data(contentsOf: $0))
    }

    private static let content = Content(srd: ContentStore.srd, books: books)

    private let content = Self.content

    @Test
    func booksCanBeRead() throws {
        for file in Self.files {
            #expect(throws: Never.self, "\(file.lastPathComponent)") {
                try StrictJSON.read(Pack.self, data: Data(contentsOf: file))
            }
        }
    }

    @Test
    func booksAreValid() {
        for problem in content.problems {
            Issue.record("\(problem.source): \(problem.issues.map { "\($0.path): \($0.message)" })")
        }
    }

    /// Books refer to each other, but work without the others.
    @Test
    func eachBookIsValidAlone() {
        for book in Self.books {
            let content = Content(srd: ContentStore.srd, books: [book])
            for problem in content.problems {
                Issue.record("\(problem.source): \(problem.issues.map { "\($0.path): \($0.message)" })")
            }
        }
    }

    /// The others can use what's in a book that's off.
    @Test
    func anyBookCanBeOff() {
        for book in Self.books {
            let content = Content(
                srd: ContentStore.srd,
                books: Self.books,
                disabledPacks: [book.id],
            )
            #expect(content.packs.count == Self.books.count)
            for problem in content.problems {
                Issue.record("without \(book.id), \(problem.source): \(problem.issues.map { "\($0)" })")
            }
        }
    }

    /// Imports tend to miss some, or leave them as text.
    @Test
    func classesHaveAbilityScoreImprovements() {
        for entry in ([ContentStore.srd] + Self.books).flatMap({ $0.entries }) {
            guard case .characterClass = entry.details else { continue }
            let levels = improvementLevels(entry.grants, gainedAt: nil)
            #expect(levels.isSuperset(of: [4, 8, 12, 16, 19]), "\(entry.id.string)")
        }
    }

    /// Where these let the player increase ability scores or pick a feat.
    private func improvementLevels(_ grants: [LeveledGrant], gainedAt: Int?) -> Set<Int> {
        grants.reduce(into: []) { levels, leveled in
            let level = leveled.level ?? gainedAt
            switch leveled.grant {
            case .entry(let id):
                guard let entry = content.entries[id] else { return }
                levels.formUnion(improvementLevels(entry.grants, gainedAt: level))
            case .choice(let choice):
                switch choice.from {
                case .abilityScores: levels.insert(level ?? 1)
                case .entries(let filter): if filter.kind == .feat { levels.insert(level ?? 1) }
                case .options(let options):
                    for option in options {
                        levels.formUnion(improvementLevels(option.grants, gainedAt: level))
                    }
                case .proficiencies, .expertise, .spellcastingAbility: break
                }
            default: break
            }
        }
    }

    /// Every subclass, with races, backgrounds, and choices that vary.
    @Test(arguments: [3, 11, 20], 0..<4)
    func everySubclassWorks(level: Int, part: Int) {
        let entries = content.entries.values.sorted { $0.id.string < $1.id.string }
        let races = entries.filter { if case .race = $0.details { true } else { false } }
        let backgrounds = entries.filter { if case .background = $0.details { true } else { false } }
        var index = level
        for entry in entries {
            guard case .subclass(let subclass) = entry.details else { continue }
            index += 1
            // The parts run at once.
            guard index % 4 == part else { continue }
            var character = PlayerCharacter(name: "Test")
            character.classes = [.init(id: subclass.characterClass, level: level)]
            character.race = races[index % races.count].id
            character.background = backgrounds.isEmpty ? nil : backgrounds[index % backgrounds.count].id
            character.baseAbilities = Dictionary(uniqueKeysWithValues: Ability.allCases.map { ($0, 14) })
            character = answer(character, subclass: entry.id, seed: index)
            let sheet = Sheet.derive(character: character, content: content)
            let label = "\(entry.id.string) \(level), \(character.race!.string)"
            #expect(sheet.choices.contains { $0.answer == [entry.id.string] }, "\(label)")
            let warnings = sheet.warnings.filter {
                !$0.contains("already have") && !$0.contains(" needs ")
                    && !$0.contains("can't go above") && !$0.contains("has to go to a different ability")
            }
            #expect(warnings == [], "\(label)")
            for choice in sheet.choices where !choice.isOptional {
                #expect(choice.answer.count == choice.count, "\(label): \(choice.name) of \(choice.source.name)")
            }
            for spell in sheet.spells {
                #expect(!spell.castings.isEmpty, "\(label): \(spell.name)")
            }
        }
    }

    private func answer(_ character: PlayerCharacter, subclass: EntryID, seed: Int) -> PlayerCharacter {
        var character = character
        for _ in 0..<12 {
            let open = Sheet.derive(character: character, content: content).choices.filter {
                $0.answer.count < $0.count && !$0.isOptional
            }
            guard !open.isEmpty else { break }
            for choice in open.sorted(by: { $0.options.count < $1.options.count }) {
                let options = choice.options.map { $0.value }
                guard !options.contains(subclass.string) else {
                    character.answers[choice.id] = [subclass.string]
                    continue
                }
                let taken = Set(character.answers.values.joined())
                let allowed = options.filter { isAllowed(option: $0, source: choice.source.id) }
                let free = allowed.filter { !taken.contains($0) }
                let pool = choice.maximumEach > 1 || free.count < choice.count ? allowed : free
                character.answers[choice.id] = (0..<min(choice.count, pool.count)).map {
                    pool[(seed * 7 + $0) % pool.count]
                }
            }
        }
        return character
    }

    /// Feats that give another class's feature, such as an Eldritch Invocation,
    /// only allow the ones without prerequisites.
    private func isAllowed(option: String, source: EntryID) -> Bool {
        guard
            let source = content.entries[source],
            case .feat = source.details,
            let entry = content.entries.values.first(where: { $0.id.string == option }),
            case .classFeature = entry.details
        else { return true }
        return entry.minimumLevel == nil && entry.details.prerequisites == nil
    }
}
