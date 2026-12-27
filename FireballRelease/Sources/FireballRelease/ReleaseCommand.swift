import AllezKit
import ArgumentParser

private let project = Project(
    name: "fireball",
    versionSource: .xcconfig(path: "Version.xcconfig", key: "MARKETING_VERSION"),
    products: [
        .xcodeApp(projectPath: "FireballGUI/FireballGUI.xcodeproj", scheme: "FireballGUI"),
        .swiftPMExecutable(packagePath: "FireballServer", product: "fireball"),
    ],
    testCommand: { buildDirectory in ["make", "test", "SCRATCH=\(buildDirectory.path)"] },
    testTools: ["make", "node"],
)

@main
struct ReleaseCommand: AsyncParsableCommand {
    static let configuration = project.commandConfiguration

    @OptionGroup
    var options: ReleaseOptions

    func run() async throws {
        try await Release(project: project, options: options).run()
    }
}
