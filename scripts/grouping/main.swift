// Prints how the Apple apps place the sample category names, in the same format as Android's harness
// (make_expected.py), so check.yml can compare the two (3.34 EPG, 3.35 Movies):
//   swiftc -o /tmp/grouping Shared/Categories.swift Shared/CategoryGrouping.swift Shared/VodModels.swift \
//       Shared/VodGrouping.swift scripts/grouping/main.swift
//   /tmp/grouping scripts/grouping/samples.txt /tmp/epg.txt scripts/grouping/vod-samples.txt /tmp/vod.txt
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

func vdump(_ rows: [VodGrouping.Row], _ path: String, _ out: inout [String]) {
    for r in rows {
        switch r {
        case .folder(_, let name, let inner): vdump(inner, path.isEmpty ? name : path + " > " + name, &out)
        case .cat(let c): out.append(path + " :: " + c.label + " [" + c.id + "]")
        }
    }
}

func lines(_ path: String) -> [String] {
    let text = try! String(contentsOfFile: path, encoding: .utf8)
    return text.split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
}

let args = CommandLine.arguments
var out: [String] = []
dump(CategoryGrouping.build(lines(args[1]).enumerated().map { ChannelCategory(id: "c\($0.offset)", name: $0.element) }), "", &out)
try! (out.joined(separator: "\n") + "\n").write(toFile: args[2], atomically: true, encoding: .utf8)

SortingDictionary.load(sorting: URL(fileURLWithPath: "Shared/sorting.json"))
SortingDictionary.load(world: URL(fileURLWithPath: "Shared/vod-world.json"))
let cats = lines(args[3]).enumerated().map { VodCategory(id: "v\($0.offset)", name: $0.element, kind: .movie) }
let favs = Set(cats.filter { VodGrouping.isNewReleases($0.name) }.map(\.key))
let res = VodGrouping.build(.movie, cats, favourites: favs)
var vout = res.top.map { "Favourites :: " + $0.label + " [" + $0.id + "]" }
vdump(res.rows, "", &vout)
try! (vout.joined(separator: "\n") + "\n").write(toFile: args[4], atomically: true, encoding: .utf8)
