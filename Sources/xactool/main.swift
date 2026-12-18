import AssetKit
import Foundation

let stdout = FileHandle.standardOutput
let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)

do {
    let tool = try ACTool(arguments: Array(CommandLine.arguments.dropFirst()))
    stdout.write(try await tool.run(workingDirectory: cwd))
} catch {
    stdout.write(error.output)
    exit(error.exitCode)
}
