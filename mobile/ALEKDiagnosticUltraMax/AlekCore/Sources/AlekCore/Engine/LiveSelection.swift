import Foundation

extension DiagnosticEngine {
    /// მთავარი ეკრანისთვის საკმარისი მაჩვენებლები, მნიშვნელობის მიხედვით დალაგებული
    public static let keyPIDs: [UInt8] = [0x0C, 0x0D, 0x05, 0x42, 0x04, 0x0B, 0x10, 0x0F, 0x11, 0x2F, 0x5C, 0x23, 0x5E, 0x06, 0x07]

    public static func key(_ all: [LiveCommand]) -> [LiveCommand] {
        keyPIDs.compactMap { p in all.first { $0.payload == [0x01, p] } }
    }

    public func voltage() async throws -> Double? { try await guarded { try await self.session.readVoltage() } }
    public var isLinked: Bool { get async { await channel.isOpen } }

    static func readable(_ c: LiveCommand) -> Bool { c.payload.first.map { $0 == 0x21 || $0 == 0x22 } ?? false }

    /// ერთი ბლოკის ცოცხალი მონაცემები: სტანდარტული PID-ები, ბლოკის საკუთარი ბაზა (Stellantis) და მოდელის სიგნალები
    public func moduleCommands(_ m: ModuleReport, vehicle v: VehicleProfile) async throws -> (standard: [LiveCommand], extended: [LiveCommand]) {
        let std = supported[m.address.resp ?? 0] != nil ? try await saeCommands().filter { $0.address.resp == m.address.resp } : []
        var ext: [LiveCommand] = []
        if let e = m.psaECU { ext += try catalog.psaCommands(ecu: e, address: m.address) }
        if let s = try catalog.signalSources(make: v.make, model: v.model).exact {
            ext += try catalog.commands(vehicle: s.id, year: v.year, liveOnly: true).filter { $0.address.req == m.address.req && $0.address.ext == m.address.ext }
        }
        for x in try catalog.extraVehicles(make: v.make, model: v.model, year: v.year) where x.commands > 0 {
            ext += try catalog.extraCommands(x).filter { $0.address.req == m.address.req && $0.address.ext == m.address.ext }
        }
        return (std, LiveCommand.union(ext.filter(Self.readable)))
    }

    /// მოდელის ყველა დამატებითი სიგნალი: ზუსტი წყაროები ჯერ, შემდეგ იმავე პლატფორმის მოდელები (ჯგუფის სახელში ჩანს).
    /// `related` — როცა ზუსტი მოდელი ბაზაში არ არის და მხოლოდ მონათესავე გამოიყენება
    public nonisolated func extendedCommands(vehicle v: VehicleProfile, limit: Int = 400) throws -> (commands: [LiveCommand], related: String?) {
        let s = try catalog.signalSources(make: v.make, model: v.model)
        let extra = try catalog.extraVehicles(make: v.make, model: v.model, year: v.year).filter { $0.commands > 0 }
        var all: [LiveCommand] = [], related: String?
        if let x = s.exact { all += try catalog.commands(vehicle: x.id, year: v.year, liveOnly: true) }
        for x in extra where x.exact { all += try catalog.extraCommands(x) }
        for x in extra where !x.exact { if all.isEmpty { related = x.title }; all += try catalog.extraCommands(x) }
        if all.isEmpty, let x = s.related.first { related = x.make + " " + x.model; all = try catalog.commands(vehicle: x.id, year: v.year, liveOnly: true) }
        return (Array(LiveCommand.union(all.filter(Self.readable)).prefix(limit)), related)
    }
}

/// ორი შემოწმების შედარება. ბლოკი, რომელიც ერთ-ერთში არ შემოწმებულა, „გამქრალში“ არ ითვლება.
public struct Comparison: Sendable, Equatable {
    public struct Item: Sendable, Equatable, Identifiable { public var id: String { module + dtc.id }; public let module: String; public let dtc: FoundDTC }
    public var added: [Item] = [], gone: [Item] = [], same: [Item] = []
    /// ბლოკები, რომლებიც ახლა ვერ შემოწმდა და ძველ შეცდომებზე ვერაფერს ვიტყვით
    public var unknown: [Item] = []

    public init(old: ScanReport, new: ScanReport) {
        let o = Dictionary(old.modules.map { ($0.address, $0) }, uniquingKeysWith: { a, _ in a })
        let n = Dictionary(new.modules.map { ($0.address, $0) }, uniquingKeysWith: { a, _ in a })
        for m in new.modules {
            let before = Set((o[m.address]?.dtcs ?? []).map(\.raw.full))
            for d in m.dtcs { if before.contains(d.raw.full) { same.append(Item(module: m.titleKA, dtc: d)) } else { added.append(Item(module: m.titleKA, dtc: d)) } }
        }
        for m in old.modules {
            let now = n[m.address], after = Set((now?.dtcs ?? []).map(\.raw.full))
            for d in m.dtcs where !after.contains(d.raw.full) {
                if let now, now.reachable, now.dtcRead { gone.append(Item(module: m.titleKA, dtc: d)) } else { unknown.append(Item(module: m.titleKA, dtc: d)) }
            }
        }
    }
    /// წინა შემოწმება იმავე ავტომობილზე
    public static func previous(of r: ScanReport, in all: [ScanReport]) -> ScanReport? {
        all.filter { $0.id != r.id && $0.date < r.date && $0.simulation == r.simulation && ($0.vin != nil && r.vin != nil ? $0.vin == r.vin : $0.vehicle.id == r.vehicle.id) }.max { $0.date < $1.date }
    }
}
