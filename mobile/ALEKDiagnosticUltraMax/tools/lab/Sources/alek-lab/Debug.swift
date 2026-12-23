import Foundation
import AlekCore
enum DebugRun {
    static func run(_ cat: Catalog) async throws {
        let (v, p) = try SimBuilder.demo(catalog: cat)
        let e = DiagnosticEngine(link: SimELM(vehicle: v), catalog: cat, timeScale: 0.02)
        let r = try await e.fullScan(vehicle: p) { _ in }
        for m in r.modules { print(m.health, m.address.label, m.zone, m.titleKA, m.dtcs.map { "\($0.raw.full) \($0.info.titleKA) [\($0.health)] \($0.info.causes.count)" }, m.reachable, m.noteKA) }
        print(r.notes, r.seconds)
        for i in Advisor.insights(r) { print("•", i.title, "—", i.text) }
        for i in Advisor.plan(r).prefix(8) { print("→", i.cause, "|", i.action, i.weight, i.codes) }
    }
}
