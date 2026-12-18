import Foundation

/// The ld64-style dependency info file written by `--export-dependency-info`:
/// a sequence of records, each an opcode byte followed by a NUL-terminated
/// string.
struct DependencyInfo: Sendable {
    var version: String
    var inputs: [String]
    var outputs: [String]

    func data() -> Data {
        var data = Data()
        func record(_ opcode: UInt8, _ string: String) {
            data.append(opcode)
            data.append(contentsOf: Array(string.utf8))
            data.append(0)
        }
        record(0x00, version)
        for input in inputs { record(0x10, input) }
        for output in outputs { record(0x40, output) }
        return data
    }
}
