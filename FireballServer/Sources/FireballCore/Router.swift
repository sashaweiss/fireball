import Foundation

/// The web UI, by file name, compiled in from `public/`. A file added there
/// needs an entry here.
let uiFiles: [String: Data] = [
    "index.html": Data(PackageResources.index_html),
    "style.css": Data(PackageResources.style_css),
    "app.js": Data(PackageResources.app_js),
    "api.js": Data(PackageResources.api_js),
    "appearance.js": Data(PackageResources.appearance_js),
    "back.js": Data(PackageResources.back_js),
    "build.js": Data(PackageResources.build_js),
    "characters.js": Data(PackageResources.characters_js),
    "classes.js": Data(PackageResources.classes_js),
    "content.js": Data(PackageResources.content_js),
    "dice.js": Data(PackageResources.dice_js),
    "dom.js": Data(PackageResources.dom_js),
    "entry.js": Data(PackageResources.entry_js),
    "form.js": Data(PackageResources.form_js),
    "layout.js": Data(PackageResources.layout_js),
    "markdown.js": Data(PackageResources.markdown_js),
    "packs.js": Data(PackageResources.packs_js),
    "picker.js": Data(PackageResources.picker_js),
    "schema.js": Data(PackageResources.schema_js),
    "sheet.js": Data(PackageResources.sheet_js),
    "theme.js": Data(PackageResources.theme_js),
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
    /// An image's file name.
    let portrait: String?
}

struct CharacterList: Encodable {
    let characters: [CharacterSummary]
    /// Files that can't be used.
    let problems: [ContentProblem]
}

struct CharacterImport: Encodable {
    let id: UUID
    let name: String
    /// False if the player has to choose what to do about `existing` first.
    let isAdded: Bool
    let existing: String?
}

/// Entries to save together, such as a class and its features.
struct SavedEntries: Codable {
    /// The homebrew pack to put them in. Nil for wherever they are.
    let pack: String?
    let entries: [Entry]
}

struct PackProfile: Codable {
    let name: String
    let author: String?
    let version: String?
}

struct Notice: Codable {
    /// The names of packs that were changed to work with this version, until
    /// the player dismisses this.
    let updatedPacks: [String]
}

struct PacksEnabled: Codable {
    let packs: [String]
    let isEnabled: Bool
}

struct EntryResponse: Encodable {
    let entry: Entry
    let pack: String
    let packID: String
    let isHomebrew: Bool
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
    private let notice: UpdateNotice

    /// Keeps characters and homebrew in `directory`.
    public init(version: String, directory: URL) {
        self.version = version
        characters = CharacterStore(directory: directory)
        content = ContentStore(directory: directory)
        notice = UpdateNotice(directory: directory)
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
        } catch let error as NewerVersionError {
            return .error(error.description, status: 400)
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
        case ("GET", "notice", 1):
            return .json(Notice(updatedPacks: notice.packs))
        case ("POST", "notice", 2) where path[1] == "dismiss":
            let shown = try StrictJSON.decode(Notice.self, data: request.body)
            try notice.dismiss(packs: shown.updatedPacks)
            return .json(["ok": true])
        case ("GET", "characters", 1):
            let content = await content.content()
            let (characters, problems) = await characters.all()
            return .json(CharacterList(
                characters: characters.map { summary(character: $0, content: content) },
                problems: problems,
            ))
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
            return .json(await sheet(try await characters.add(character)), status: 201)
        case ("GET", "characters", 2):
            guard let id else { throw CharacterError.notFound }
            return .json(await sheet(try await characters.character(id: id)))
        case ("DELETE", "characters", 2):
            guard let id else { throw CharacterError.notFound }
            try await characters.delete(id: id)
            return .json(["ok": true])
        case ("GET", "characters", 3) where path[2] == "file":
            guard let id else { throw CharacterError.notFound }
            let character = try await characters.exported(id: id)
            return .download(name: "\(character.fileName).json", body: try StrictJSON.write(character))
        case ("GET", "images", 2):
            guard let image = await characters.image(name: path[1]) else {
                return .error("not found", status: 404)
            }
            // A name always means the same image.
            return Response(
                contentType: image.contentType,
                body: image.data,
                headers: ["Cache-Control": "max-age=31536000, immutable"],
            )
        case ("POST", "characters", 2):
            return try await importCharacter(data: request.body, method: path[1])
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
            let saved = try StrictJSON.decode(SavedEntries.self, data: request.body)
            guard let first = saved.entries.first else { throw ContentError("nothing to save") }
            try await content.save(saved.entries, packID: saved.pack)
            return await entry(id: first.id.string)
        case (_, "packs", _):
            return try await packs(request, path: Array(path.dropFirst()))
        case (_, "entries", 2...):
            // IDs can contain slashes.
            return try await entry(request, id: path.dropFirst().joined(separator: "/"))
        default:
            return .error("not found", status: 404)
        }
    }

    /// Adds a character from a file. With `import`, one that's already here is
    /// left alone, for the player to choose `replace` or `copy`.
    private func importCharacter(data: Data, method: String) async throws -> Response {
        guard ["import", "replace", "copy"].contains(method) else {
            return .error("not found", status: 404)
        }
        var character = try PlayerCharacter.read(data: data)
        var existing: String?
        if method == "copy" {
            character = character.copy()
        } else {
            do {
                existing = try await characters.character(id: character.id).name
            } catch CharacterError.notFound {
            } catch let error as NewerVersionError {
                throw error
            } catch {
                return .error(
                    "You already have a file for this character, but it can't be read. "
                        + "Fix or move it first: \(error)",
                    status: 409,
                )
            }
        }
        if existing == nil {
            try await characters.add(character)
        } else if method == "replace" {
            let replacement = character
            _ = try await characters.update(id: character.id) { $0 = replacement }
        }
        return .json(CharacterImport(
            id: character.id,
            name: character.name,
            isAdded: existing == nil || method == "replace",
            existing: existing,
        ))
    }

    private func sheet(_ character: PlayerCharacter) async -> Sheet {
        await Sheet.derive(character: character, content: content.content())
    }

    private func summary(character: PlayerCharacter, content: Content) -> CharacterSummary {
        let race = character.subrace(content: content)?.name
            ?? character.race.flatMap { content.entries[$0]?.name }
        let classes = character.classes.map {
            "\(content.name(id: $0.id)) \($0.level)"
        }
        return CharacterSummary(
            id: character.id,
            name: character.name,
            description: ([race].compactMap { $0 } + [classes.joined(separator: " / ")])
                .joined(separator: " "),
            portrait: character.appearance?.portrait,
        )
    }

    private func entry(_ request: Request, id: String) async throws -> Response {
        switch request.method {
        case "GET":
            return await entry(id: id)
        case "DELETE":
            try await content.delete(id: EntryID(string: id))
            return .json(["ok": true])
        default:
            return .error("unsupported method", status: 405)
        }
    }

    private func packs(_ request: Request, path: [String]) async throws -> Response {
        switch (request.method, path.first, path.count) {
        case ("GET", nil, _):
            return .json(await content.packs())
        case ("POST", nil, _):
            let profile = try StrictJSON.decode(PackProfile.self, data: request.body)
            return .json(["id": try await content.addPack(name: profile.name)], status: 201)
        case ("POST", "check", 1):
            return .json(try await content.checkImport(data: request.body))
        case ("POST", "import", 2) where ["book", "homebrew"].contains(path[1]):
            try await content.importPack(
                data: request.body,
                isHomebrew: path[1] == "homebrew",
            )
            return .json(["ok": true], status: 201)
        case ("POST", "replace", 1):
            try await content.replacePack(data: request.body)
            return .json(["ok": true])
        case ("POST", "enabled", 1):
            let change = try StrictJSON.decode(PacksEnabled.self, data: request.body)
            try await content.setPacks(ids: change.packs, isEnabled: change.isEnabled)
            return .json(["ok": true])
        case ("GET", let id?, 2) where path[1] == "file":
            let (name, data) = try await content.exportPack(id: id)
            return .download(name: name, body: data)
        case ("POST", let id?, 2) where path[1] == "copy":
            return .json(try await content.copyPack(id: id), status: 201)
        case ("POST", let id?, 1):
            let profile = try StrictJSON.decode(PackProfile.self, data: request.body)
            try await content.updatePack(id: id, profile: profile)
            return .json(["ok": true])
        case ("DELETE", let id?, 1):
            try await content.removePack(id: id)
            return .json(["ok": true])
        default:
            return .error("not found", status: 404)
        }
    }

    private func entry(id: String) async -> Response {
        let rejected = await content.rejected().first { $0.entry.id.string == id }
        let content = await content.content()
        if let rejected {
            return .json(
                EntryResponse(
                    entry: rejected.entry,
                    pack: rejected.pack.name,
                    packID: rejected.pack.id,
                    isHomebrew: true,
                    bases: nil,
                    issues: rejected.issues,
                ),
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
                packID: pack.id,
                isHomebrew: !content.bookIDs.contains(pack.id),
                bases: bases,
                issues: nil,
            ),
        )
    }
}
