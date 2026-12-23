import Foundation
import AlekCore
enum DebugRun {
    static func run(_ cat: Catalog, line: Bool) async throws {
        let (v, p) = try line ? SimBuilder.line() : SimBuilder.demo(catalog: cat)
        let e = DiagnosticEngine(link: SimELM(vehicle: v), catalog: cat, timeScale: 0.02)
        let r = try await e.fullScan(vehicle: p) { _ in }
        for m in r.modules { print(m.health, m.address.label, m.zone, m.titleKA, m.dtcs.map { "\($0.raw.full) \($0.info.mainKA) [\($0.health)] \($0.info.causes.count)" }, m.reachable, m.noteKA) }
        print(r.notes, r.seconds)
        DiagnosisScenarios.show(r)
    }
}
