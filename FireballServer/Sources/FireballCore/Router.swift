import Foundation

/// The web UI, by file name, compiled in from `public/`. A file added there
/// needs an entry here.
let uiFiles: [String: Data] = [
    "index.html": Data(PackageResources.index_html),
    "style.css": Data(PackageResources.style_css),
    "app.js": Data(PackageResources.app_js),
    "api.js": Data(PackageResources.api_js),
    "build.js": Data(PackageResources.build_js),
    "characters.js": Data(PackageResources.characters_js),
    "content.js": Data(PackageResources.content_js),
    "dice.js": Data(PackageResources.dice_js),
    "dom.js": Data(PackageResources.dom_js),
    "entry.js": Data(PackageResources.entry_js),
    "form.js": Data(PackageResources.form_js),
    "markdown.js": Data(PackageResources.markdown_js),
    "picker.js": Data(PackageResources.picker_js),
    "schema.js": Data(PackageResources.schema_js),
    "sheet.js": Data(PackageResources.sheet_js),
    "tray.js": Data(PackageResources.tray_js),
    "favicon.svg": Data(PackageResources.favicon_svg),
]

private let contentTypes = [
    "html": "text/html; charset=utf-8",
    "css": "text/css; charset=utf-8",
    "js": "text/javascript; charset=utf-8",
    "svg": "image/svg+xml",
]

struct Hello: Codable {
    /// The running server's version.
    let fireball: String
}

struct CharacterSummary: Encodable {
    let id: UUID
    let name: String
    let description: String
}

struct EntryResponse: Encodable {
    let entry: Entry
    let pack: String
    let isHomebrew: Bool
    /// The entry before the player's edit, if there's one.
    let original: Entry?
    /// Whether an update changed the original after the edit.
    let isEditOutdated: Bool
    /// What a variant can be a version of.
    let bases: [Sheet.Reference]?
    /// Set if the entry can't be used, because of these or others in its pack.
    let issues: [ContentIssue]?
}

/// What a form needs to show next to the fields that are wrong.
struct IssuesResponse: Encodable {
    let error: String
    let issues: [ContentIssue]
}

public struct Router: Sendable {
    private let version: String
    private let characters: CharacterStore
    private let content: ContentStore

    /// Keeps characters and homebrew in `directory`.
    public init(version: String, directory: URL) {
        self.version = version
        characters = CharacterStore(directory: directory)
        content = ContentStore(directory: directory)
    }

    func handle(_ request: Request) async -> Response {
        if let denial = LocalGuard.denial(request: request) { return denial }
        let path = request.path.split(separator: "/").map { String($0) }
        do {
            if path.first == "api" {
                return try await api(request, path: Array(path.dropFirst()))
            }
            guard request.method == "GET" else {
                return .error("unsupported method", status: 405)
            }
            return file(path: path)
        } catch let error as CharacterError {
            switch error {
            case .notFound: return .error(error.description, status: 404)
            case .alreadyExists: return .error(error.description, status: 409)
            }
        } catch let error as CharacterChange.Rejection {
            return .error(error.description, status: 400)
        } catch let error as ContentError {
            return .json(
                IssuesResponse(error: error.description, issues: error.issues),
                status: 400,
            )
        } catch {
            return .error("\(error)", status: 500)
        }
    }

    /// Pages are drawn by the browser, so they all get the same file.
    private func file(path: [String]) -> Response {
        let name = switch path.first {
        case nil, "characters", "content": "index.html"
        default: path.joined(separator: "/")
        }
        guard let body = uiFiles[name] else {
            return .error("not found", status: 404)
        }
        let fileExtension = (name as NSString).pathExtension
        return Response(
            contentType: contentTypes[fileExtension] ?? "application/octet-stream",
            body: body,
        )
    }

    // MARK: - API

    private func api(_ request: Request, path: [String]) async throws -> Response {
        let id = path.count > 1 ? UUID(uuidString: path[1]) : nil
        switch (request.method, path.first, path.count) {
        case ("GET", "hello", 1):
            return .json(Hello(fireball: version))
        case ("GET", "characters", 1):
            let content = await content.content()
            return .json(await characters.all().map { summary(character: $0, content: content) })
        case ("POST", "characters", 1):
            let profile = try StrictJSON.decode(
                CharacterChange.Profile.self,
                data: request.body,
            )
            guard let name = profile.name else {
                throw CharacterChange.Rejection("a character needs a name")
            }
            var character = PlayerCharacter(name: name)
            try await CharacterChange.profile(profile)
                .apply(to: &character, content: content.content())
            try await characters.add(character)
            return .json(await sheet(character), status: 201)
        case ("GET", "characters", 2):
            guard let id else { throw CharacterError.notFound }
            return .json(await sheet(try await characters.character(id: id)))
        case ("DELETE", "characters", 2):
            guard let id else { throw CharacterError.notFound }
            try await characters.delete(id: id)
            return .json(["ok": true])
        case ("GET", "characters", 3) where path[2] == "file":
            guard let id else { throw CharacterError.notFound }
            return .json(try await characters.character(id: id))
        case ("POST", "characters", 3):
            guard let id else { throw CharacterError.notFound }
            guard let change = try CharacterChange(name: path[2], data: request.body) else {
                return .error("not found", status: 404)
            }
            let content = await content.content()
            let character = try await characters.update(id: id) {
                try change.apply(to: &$0, content: content)
            }
            return .json(Sheet.derive(character: character, content: content))
        case ("GET", "content", 1):
            return .json(ContentSummary(
                content: await content.content(),
                rejected: await content.rejected(),
            ))
        case ("GET", "vocabulary", 1):
            return .json(VocabularySummary(content: await content.content()))
        case ("POST", "entries", 1):
            let entry = try StrictJSON.decode(Entry.self, data: request.body)
            guard UUID(uuidString: entry.id.string) != nil else {
                throw ContentError("a new entry's ID must be a UUID")
            }
            try await content.add(entry)
            return await self.entry(id: entry.id.string, status: 201)
        case (_, "entries", 2...):
            // IDs can contain slashes.
            return try await entry(request, id: path.dropFirst().joined(separator: "/"))
        case ("DELETE", "edits", 2...):
            let id = path.dropFirst().joined(separator: "/")
            try await content.revert(id: EntryID(string: id))
            return await entry(id: id)
        default:
            return .error("not found", status: 404)
        }
    }

    private func sheet(_ character: PlayerCharacter) async -> Sheet {
        await Sheet.derive(character: character, content: content.content())
    }

    private func summary(character: PlayerCharacter, content: Content) -> CharacterSummary {
        let race = character.subrace(content: content)?.name
            ?? character.race.flatMap { content.entries[$0]?.name }
        let classes = character.classes.map {
            "\(content.entries[$0.id]?.name ?? $0.id.nameFromID) \($0.level)"
        }
        return CharacterSummary(
            id: character.id,
            name: character.name,
            description: ([race].compactMap { $0 } + [classes.joined(separator: " / ")])
                .joined(separator: " "),
        )
    }

    private func entry(_ request: Request, id: String) async throws -> Response {
        switch request.method {
        case "GET":
            return await entry(id: id)
        case "PUT":
            let entry = try StrictJSON.decode(Entry.self, data: request.body)
            guard entry.id.string == id else { throw ContentError("the ID can't change") }
            try await content.update(entry)
            return await self.entry(id: id)
        case "DELETE":
            try await content.delete(id: EntryID(string: id))
            return .json(["ok": true])
        default:
            return .error("unsupported method", status: 405)
        }
    }

    private func entry(id: String, status: Int = 200) async -> Response {
        let rejected = await content.rejected().first { $0.entry.id.string == id }
        let content = await content.content()
        if let rejected {
            return .json(
                EntryResponse(
                    entry: rejected.entry,
                    pack: rejected.pack,
                    isHomebrew: rejected.original == nil,
                    original: rejected.original,
                    isEditOutdated: false,
                    bases: nil,
                    issues: rejected.issues,
                ),
                status: status,
            )
        }
        guard
            let id = try? EntryID(string: id),
            let entry = content.entries[id],
            let pack = content.packs.first(where: { $0.entries.contains { $0.id == id } })
        else {
            return .error("not found", status: 404)
        }
        var bases: [Sheet.Reference]?
        if case .variant(let variant) = entry.details {
            bases = content.entries.values.filter { variant.bases.matches($0) }
                .map { Sheet.Reference(id: $0.id, name: $0.name) }
                .sorted { $0.name < $1.name }
        }
        return .json(
            EntryResponse(
                entry: entry,
                pack: pack.name,
                isHomebrew: !content.bookIDs.contains(pack.id),
                original: content.edits[id] == nil ? nil : content.original(id: id),
                isEditOutdated: content.isEditOutdated(id: id),
                bases: bases,
                issues: nil,
            ),
            status: status,
        )
    }
}
