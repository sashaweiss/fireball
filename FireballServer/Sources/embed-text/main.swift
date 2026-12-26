import Foundation

/// Usage: `embed-text <input> <output>`. Writes Swift code that defines
/// `EmbeddedText.<name>`, named after the input file.
let input = URL(filePath: CommandLine.arguments[1])
let output = URL(filePath: CommandLine.arguments[2])
let text = try String(contentsOf: input, encoding: .utf8)
var delimiter = "#"
while text.contains("\"\(delimiter)") || text.contains("\\\(delimiter)") { delimiter += "#" }
let code = """
enum EmbeddedText {
    static let \(input.deletingPathExtension().lastPathComponent) = \(delimiter)\"""
\(text)
\"""\(delimiter)
}
"""
try code.write(to: output, atomically: true, encoding: .utf8)
