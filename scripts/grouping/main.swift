// Prints how CategoryGrouping places the category names in a file, one line per category and folder, in the same
// format as the Android harness, so check.yml can compare the two (3.34):
//   swiftc -o /tmp/grouping Shared/Categories.swift Shared/CategoryGrouping.swift scripts/grouping/main.swift
//   /tmp/grouping scripts/grouping/samples.txt | LC_ALL=C sort | diff scripts/grouping/expected.txt -
import Foundation

struct ChannelCategory: Identifiable, Hashable, Codable {
    let id: String
    let name: String
}

func dump(_ nodes: [CategoryGrouping.Node], _ path: String, _ out: inout [String]) {
    for n in nodes {
        if n.isGroup {
            dump(n.children, path.isEmpty ? n.name : path + " > " + n.name, &out)
        } else {
            out.append(path + " :: " + n.name + " [" + n.categories[0].id + "]")
        }
    }
}

let text = try! String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
let names = text.split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
let cats = names.enumerated().map { ChannelCategory(id: "c\($0.offset)", name: $0.element) }
var out: [String] = []
dump(CategoryGrouping.build(cats), "", &out)
for line in out { print(line) }
