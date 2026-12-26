import PackagePlugin

/// Turns each JSON resource into Swift code containing its text. Unlike
/// `.embedInCode`, which writes an array of bytes, this is fast to compile.
@main
struct EmbedText: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        guard let target = target as? SourceModuleTarget else { return [] }
        let tool = try context.tool(named: "embed-text")
        return target.sourceFiles(withSuffix: ".json").map { file in
            let output = context.pluginWorkDirectoryURL
                .appending(path: file.url.deletingPathExtension().lastPathComponent + ".swift")
            return .buildCommand(
                displayName: "Embedding \(file.url.lastPathComponent)",
                executable: tool.url,
                arguments: [file.url.path(), output.path()],
                inputFiles: [file.url],
                outputFiles: [output],
            )
        }
    }
}
