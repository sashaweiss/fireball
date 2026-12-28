import AllezKit
import ArgumentParser

private let project = Project(
    name: "fireball",
    versionSource: .xcconfig(path: "Version.xcconfig", key: "MARKETING_VERSION"),
    products: [
        Product(
            fileName: { version in "fireball-\(version)-macos-app" },
            displayName: "Fireball.app (macOS)",
            artifact: .xcodeApp(
                projectPath: "FireballGUI/FireballGUI.xcodeproj",
                scheme: "FireballGUI",
            ),
        ),
        Product(
            fileName: { version in "fireball-\(version)-macos-cli-arm64" },
            displayName: "Fireball CLI (macOS, arm64)",
            artifact: .swiftPMExecutable(
                packagePath: "FireballServer",
                product: "fireball",
                architecture: .arm64,
            ),
        ),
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
