import PackagePlugin

/// Generates `Version.swift`, declaring `version` as the `MARKETING_VERSION`
/// in the repository's `Version.xcconfig`, which is also the app's version.
@main
struct VersionPlugin: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        let tool = try context.tool(named: "version-generator")
        let file = context.package.directoryURL.deletingLastPathComponent()
            .appending(path: "Version.xcconfig")
        let output = context.pluginWorkDirectoryURL.appending(path: "Version.swift")
        return [.buildCommand(
            displayName: "Generating the version",
            executable: tool.url,
            arguments: [file.path, output.path],
            inputFiles: [file],
            outputFiles: [output],
        )]
    }
}
