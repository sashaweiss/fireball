import PackagePlugin

/// Turns the SRD into Swift code containing its text. Unlike
/// `.embedInCode`, which writes an array of bytes, this is fast to compile.
@main
struct EmbedText: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        let tool = try context.tool(named: "embed-text")
        let file = context.package.directoryURL.deletingLastPathComponent()
            .appending(path: "content/srd.json")
        let output = context.pluginWorkDirectoryURL.appending(path: "srd.swift")
        return [.buildCommand(
            displayName: "Embedding \(file.lastPathComponent)",
            executable: tool.url,
            arguments: [file.path(), output.path()],
            inputFiles: [file],
            outputFiles: [output],
        )]
    }
}
