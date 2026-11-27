import Foundation

public enum ProcessListParser {
    public static func parse(_ text: String) -> [Int32: ObservedProcess] {
        var processes: [Int32: ObservedProcess] = [:]

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, let separator = line.firstIndex(where: { $0.isWhitespace }) else { continue }
            guard let pid = Int32(line[..<separator]) else { continue }
            let path = line[separator...].trimmingCharacters(in: .whitespaces)
            guard !path.isEmpty else { continue }
            processes[pid] = ObservedProcess(pid: pid, executablePath: path)
        }

        return processes
    }
}
