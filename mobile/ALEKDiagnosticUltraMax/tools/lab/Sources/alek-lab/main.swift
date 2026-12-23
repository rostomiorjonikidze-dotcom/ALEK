import Foundation
import AlekCore

setvbuf(stdout, nil, _IOLBF, 0)
let args = Array(CommandLine.arguments.dropFirst())
func opt(_ n: String) -> String? { args.firstIndex(of: "--" + n).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } }
let catalog = try Catalog(directory: URL(fileURLWithPath: opt("db") ?? "../../App/Resources/Database"))
switch args.first {
case "recordings": try Recordings.run(catalog: catalog, file: args[1], report: opt("report"), shard: opt("shard").map { let p = $0.split(separator: "/").compactMap { Int($0) }; return (p[0], p[1]) })
case "smoke": try await Smoke.run(catalog)
default: print("alek-lab recordings <jsonl> [--db dir] [--report file]")
}
