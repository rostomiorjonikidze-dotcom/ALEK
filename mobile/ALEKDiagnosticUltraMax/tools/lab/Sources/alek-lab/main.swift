import Foundation
import AlekCore

setvbuf(stdout, nil, _IOLBF, 0)
let args = Array(CommandLine.arguments.dropFirst())
func opt(_ n: String) -> String? { args.firstIndex(of: "--" + n).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } }
let catalog = try Catalog(directory: URL(fileURLWithPath: opt("db") ?? "../../App/Resources/Database"))
switch args.first {
case "recordings": try Recordings.run(catalog: catalog, file: args[1], report: opt("report"), shard: opt("shard").map { let p = $0.split(separator: "/").compactMap { Int($0) }; return (p[0], p[1]) })
case "scenarios": try await Scenarios.run(catalog, shard: opt("shard").map { let p = $0.split(separator: "/").compactMap { Int($0) }; return (p[0], p[1]) }, group: opt("group"), recordings: opt("recordings"), report: opt("report"), only: opt("only"))
case "debug": try await DebugRun.run(catalog, line: args.contains("kline"))
case "diagnose": try await DiagnosisScenarios.debug(catalog, Int(args[1])!, Int(args[2])!)
case "drives": try Drives.run(catalog, args[1], out: opt("report"))
case "decode": try DecodeServer.run(catalog)
case "klog": try LineScenarios.log(args[1])
case "extra": try ExtraServer.run(catalog)
case "tcp": try await TCPRun.run(catalog)
case "smoke": try await Smoke.run(catalog)
case "catalog": try CatalogExport.run(catalog, args[1])
default: print("alek-lab recordings <jsonl> [--db dir] [--report file]")
}
