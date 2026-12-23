import Foundation
import AlekCore
enum DebugRun {
    static func run(_ cat: Catalog) async throws {
        let codes = try cat.core.query("select code from dtc order by code") { $0.text(0) }
        var r = SeededRNG(5)
        let (v, _, _) = try Scenarios.build(cat, make: "DS", model: "DS3", year: 2017, codes: codes, rng: &r)
        var p = FaultPlan(); p.dropLinkAtCommands = [30]
        let sim = SimELM(vehicle: v, plan: p)
        let e = DiagnosticEngine(link: sim, catalog: cat, timeScale: 0.02)
        do { _ = try await e.fullScan(vehicle: VehicleProfile(make: "DS", model: "DS3", year: 2017)) { _ in } } catch { print("ERR", error) }
        for l in await e.channel.log.suffix(40) { print(l.out ? ">" : "<", l.text.replacingOccurrences(of: "\r", with: "/")) }
        // PSA ამოცნობა
        for id in [53, 338, 110] {
            print("ecu", id, try cat.psaIdents([id]), try cat.core.query("select part from psa_part where ecu=? limit 4", [.int(id)]) { $0.text(0) }, try cat.core.query("select req,resp,proto from psa_addr where ecu=?", [.int(id)]) { ($0.int(0), $0.int(1), $0.text(2)) })
        }
    }
}
