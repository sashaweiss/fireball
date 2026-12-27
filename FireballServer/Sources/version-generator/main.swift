import Foundation

/// Usage: `version-generator <xcconfig> <output>`. Writes Swift code that
/// defines `version` as the xcconfig's `MARKETING_VERSION`.
let input = URL(filePath: CommandLine.arguments[1])
let output = URL(filePath: CommandLine.arguments[2])
let prefix = "MARKETING_VERSION = "
let line = try String(contentsOf: input, encoding: .utf8)
    .split(separator: "\n")
    .first { $0.hasPrefix(prefix) }
guard let line else {
    print("error: no MARKETING_VERSION in \(input.path)")
    exit(1)
}

let code = """
/// fireball's version.
let version = "\(line.dropFirst(prefix.count))"

"""
try code.write(to: output, atomically: true, encoding: .utf8)
