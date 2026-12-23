import Foundation
import AlekCore

enum Smoke {
    static func run(_ catalog: Catalog) async throws {
        let e = SimECU(name: "ECM", address: ECUAddress(req: 0x7E0, resp: 0x7E8), style: .uds, obd: true)
        e.pids = [0x04: [80], 0x05: [130], 0x0C: [0x0C, 0x80], 0x0D: [0], 0x0F: [60], 0x10: [1, 0x40], 0x11: [40], 0x42: [0x37, 0x10], 0x01: [0x82, 7, 0x65, 0]]
        e.info = [2: [1] + Array("ZARFAMBN0G7512345".utf8), 4: [1] + Array("HD1037XX".utf8) + [UInt8](repeating: 0, count: 8)]
        e.stored = [SimDTC("P0301", ftb: 0, status: 0x2F), SimDTC("P0420", status: 0x08)]
        e.freeze = (SimDTC("P0301"), [0x05: [120], 0x0C: [0x10, 0]])
        let t = SimECU(name: "ABS", address: ECUAddress(req: 0x7E4, resp: 0x7EC), style: .uds)
        t.stored = [SimDTC("C0050", ftb: 0x13, status: 0x09)]
        for prof in AdapterProfile.all {
            var pr = prof; pr.latency = 0
            let sim = SimELM(vehicle: SimVehicle(proto: .can11_500, ecus: [e, t]), profile: pr)
            let eng = DiagnosticEngine(link: sim, catalog: catalog, timeScale: 0.05)
            do {
                let r = try await eng.fullScan(vehicle: VehicleProfile(make: "Alfa Romeo", model: "MiTo", year: 2010)) { _ in }
                print("==", prof.name, r.proto, r.vin?.text ?? "-", r.vehicle.make, "ბლოკი", r.reachable.count, "/", r.modules.count, "DTC", r.modules.flatMap(\.dtcs).map(\.raw.full), r.health, "cmds", sim.commands, String(format: "%.2f", r.seconds), r.adapter.score, r.notes.count)
            } catch { print("==", prof.name, "ERR", error, sim.history.suffix(4)) }
            await eng.disconnect()
        }
    }
}
