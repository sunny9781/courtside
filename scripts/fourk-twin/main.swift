// Prints which HD channels the Apple apps take as each 4K channel's HD version (3.121), in the same format as
// Android's harness (make_expected.py), so check.yml can compare the two:
//   swiftc -o /tmp/fourk Shared/FourKTwin.swift scripts/fourk-twin/main.swift
//   /tmp/fourk scripts/fourk-twin/fourk.txt scripts/fourk-twin/channels.txt > /tmp/fourk.txt
//   diff -u scripts/fourk-twin/expected.txt /tmp/fourk.txt
import Foundation

/// Copy of Matcher.tokens (Matcher.swift needs the whole app to compile).
enum Matcher {
    static func tokens(_ text: String) -> [String] {
        let cleaned = String(text.lowercased().map { ($0.isLetter || $0.isNumber) ? $0 : " " })
        return cleaned.split(separator: " ").map(String.init)
    }
}

func lines(_ path: String) -> [String] {
    ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init).filter { !$0.isEmpty }
}
let fourK = lines(CommandLine.arguments[1])
let channels = lines(CommandLine.arguments[2])
for f in fourK {
    let twins = FourKTwin.twins(of: f, among: channels).map { channels[$0] }
    print("\(f) [\(FourKTwin.key(f))] (\(FourKTwin.family(f))) => \(twins.joined(separator: " | "))")
}
