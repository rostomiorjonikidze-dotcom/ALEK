import Foundation

/// ბაზის მიხედვით აწყობს ვირტუალურ ავტომობილს (დემო რეჟიმი და ავტომატური ტესტები)
public enum SimBuilder {
    /// სწორი საკონტროლო ნიშნის მქონე გამოგონილი VIN
    public static func vin(wmi: String, _ r: inout SeededRNG) -> String {
        let a = Array("ABCDEFGHJKLMNPRSTUVWXYZ0123456789")
        var c = Array(wmi.padding(toLength: 3, withPad: "A", startingAt: 0))
        while c.count < 11 { c.append(a.randomElement(using: &r)!) }
        c[9] = "G"
        while c.count < 17 { c.append(Character(String(Int.random(in: 0...9, using: &r)))) }
        let digits = "0123456789X"
        for d in digits { c[8] = d; if VIN.check(c) { break } }
        return String(c)
    }
    public static func wmi(make: String) -> String? { VIN.wmi.filter { $0.value == make && $0.key.count == 3 }.keys.sorted().first }

    public static func infoVIN(_ v: String) -> [UInt8] { [1] + Array(v.utf8) }

    public static func enginePIDs(diesel: Bool, _ r: inout SeededRNG) -> [UInt8: [UInt8]] {
        var p: [UInt8: [UInt8]] = [
            0x01: [0, diesel ? 0x0F : 0x07, diesel ? 0xEB : 0x65, 0], 0x04: [75], 0x05: [130], 0x06: [130], 0x07: [133], 0x0B: [35], 0x0C: [0x0C, 0x80], 0x0D: [0], 0x0E: [142],
            0x0F: [63], 0x10: [0x01, 0x54], 0x11: [38], 0x13: [3], 0x1C: [6], 0x1F: [0, 240], 0x21: [0, 0], 0x23: [0x0D, 0xAC], 0x2F: [140], 0x31: [4, 0], 0x33: [100], 0x42: [0x37, 0x14], 0x46: [58], 0x5C: [131]
        ]
        if diesel { p[0x0E] = nil; p[0x06] = nil; p[0x07] = nil } else { p[0x15] = [120, 0xFF]; p[0x34] = [0x80, 0, 0x80, 0] }
        p[0x04] = [UInt8.random(in: 40...110, using: &r)]
        return p
    }

    /// დემო: Peugeot 308 — ძრავა, ABS, კუზოვი და სხვა; მონაცემები დროში იცვლება
    public static func demo(catalog: Catalog) throws -> (SimVehicle, VehicleProfile) {
        var r = SeededRNG(3008)
        let prof = VehicleProfile(make: "Peugeot", model: "3008", year: 2018, engine: "1.5 BlueHDi")
        let cars = try catalog.psaCars(make: "Peugeot", model: "3008", year: 2018)
        var ecus: [SimECU] = []
        let start = Date()
        let e = SimECU(name: "ძრავა", address: ECUAddress(req: 0x7E0, resp: 0x7E8), style: .uds, obd: true)
        e.pids = enginePIDs(diesel: true, &r)
        e.pids[0x01] = [0x82, 0x0F, 0xEB, 0x00]; e.pids[0x70] = [0x03, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        e.info = [2: infoVIN("VF3MCYHZRJS123456"), 4: [1] + Array("9807843480".utf8) + [UInt8](repeating: 0, count: 6), 6: [1, 0x1A, 0x2B, 0x3C, 0x4D]]
        e.stored = [SimDTC("P0299", ftb: 0x00, status: 0x2F)]
        e.pending = [SimDTC("P2463", ftb: 0x00, status: 0x04)]
        e.freeze = (SimDTC("P0299"), [0x04: [200], 0x05: [132], 0x0B: [120], 0x0C: [0x21, 0x10], 0x0D: [87], 0x0F: [70]])
        e.monitors = [0x21: [0x21, 0x80, 0x24, 0, 90, 0, 20, 0, 255], 0x31: [0x31, 0x83, 0x1A, 0, 40, 0, 10, 0, 90], 0xB0: [0xB0, 0x81, 0x1A, 0, 12, 0, 0, 0, 30], 0xA2: [0xA2, 0x0B, 0x24, 0, 0, 0, 0, 0, 10]]
        let v = SimVehicle(proto: .can11_500, ecus: [])
        e.dynamic = { [weak v] p in
            let t = Date().timeIntervalSince(start), stand = v?.standing.map { Date().timeIntervalSince($0) }
            let k = stand.map { $0 < 5 ? 0.02 : 0.895 } ?? (sin(t / 6) + 1) / 2, rev = 820 + 2100 * k * k
            switch p {
            case 0x04: return [UInt8(45 + 120 * k)]
            case 0x0B: return [UInt8(100 + 60 * k)]
            case 0x0C: let v = Int(rev * 4); return [UInt8(v >> 8), UInt8(v & 255)]
            case 0x0D: return [stand == nil ? UInt8(90 * k) : 0]
            case 0x70:      // ტურბო: მოთხოვნილი და ნამდვილი წნევა (P0299)
                let c = Int((100 + 110 * k) * 32), a = Int((100 + 48 * k) * 32)
                return [0x03, UInt8(c >> 8), UInt8(c & 255), UInt8(a >> 8), UInt8(a & 255), 0, 0, 0, 0, 0]
            case 0x10: let v = Int((9 + 60 * k) * 100); return [UInt8(v >> 8), UInt8(v & 255)]
            case 0x05: return [UInt8(min(132, 95 + t / 3))]
            case 0x23: let v = Int(2800 + 9000 * k); return [UInt8(v >> 8), UInt8(v & 255)]
            case 0x42: let v = Int(14100 + 150 * sin(t)); return [UInt8(v >> 8), UInt8(v & 255)]
            case 0x11: return [UInt8(30 + 160 * k)]
            default: return nil
            }
        }
        ecus.append(e)
        var used: Set<UInt32> = [0x7E0]
        var zones: [String: Int] = [:]
        let order = ["brakes", "airbag", "steering", "body", "climate", "transmission", "cluster", "lights", "battery", "tires", "media", "adas", "doors", "suspension", "engine"]
        let all = try catalog.psaCandidates(cars: Array(cars.prefix(1))).enumerated().sorted { a, b in
            let x = order.firstIndex(of: a.element.zone) ?? 99, y = order.firstIndex(of: b.element.zone) ?? 99
            return x != y ? x < y : a.offset < b.offset
        }.map(\.element)
        for c in all where !c.address.is29 && used.insert(c.address.req).inserted {
            zones[c.zone, default: 0] += 1
            guard zones[c.zone]! <= 1, let id = try catalog.psaIdents(c.psaIDs + c.psaGuess).first else { continue }
            let s = SimECU(name: c.titleKA, address: c.address, style: id.ident.count == 3 ? .uds : .kwp)
            fill(s, ident: id, part: try part(catalog, id.id) ?? "9800000080")
            if let l = try? catalog.psaCommands(ecu: id.id, address: c.address).prefix(12) { for x in l { s.data[x.payload] = r.bytes(max(1, x.signals.map(\.needsBytes).max() ?? 1)) } }
            if c.zone == "brakes" || c.zone == "climate" { s.stored = try codes(catalog, id.id, 1, &r); if c.zone == "climate" { s.stored = s.stored.map { var d = $0; d.status = s.style == .uds ? 0x08 : 0x21; return d } } }
            ecus.append(s)
            if ecus.count >= 14 { break }
        }
        v.ecus = ecus
        return (v, prof)
    }

    /// ძველი მანქანა K-Line-ით: ძრავა კონექტორის მე-7 კონტაქტზე, ABS 1-ლზე, ბალიშები მე-3-ზე.
    /// ABS-ის პასუხები ნამდვილია: Bosch ABS 8.0, ჩაწერილი ELM327-ით Opel Combo 2007-ზე (18 00 FF 00 → 58 01 E1 05 E4).
    public static func line(home: OBDProtocol = .kwpFast, abs: ECUAddress.Line = .fast) -> (SimVehicle, VehicleProfile) {
        var r = SeededRNG(937)
        let e = SimECU(name: "ძრავა", address: ECUAddress(req: 0x10, resp: 0x10), style: .kwp, obd: true)
        e.pids = enginePIDs(diesel: true, &r); e.pids[0x0C] = [0, 0]; e.stored = [SimDTC("P0340", status: 0x68)]
        let b = SimECU(name: "ABS", address: .line(0x28, abs), style: .kwp); b.pin = 1; b.stored = [SimDTC("U2105", status: 0xE4)]; b.pendingFirst = true
        b.data[[0x1A, 0x80]] = Array("13182319 HG".utf8) + [0x01, 0x71] + Array("ABS8.0".utf8) + [0x02, 0x65, 0x80, 0x04] + Array("C382440802 0".utf8)
        let s = SimECU(name: "ბალიშები", address: .line(0x58, .fast), style: .kwp); s.pin = 3
        return (SimVehicle(proto: home, ecus: [e, b, s]), VehicleProfile(make: "Alfa Romeo", model: "GT", year: 2006))
    }

    public static func part(_ c: Catalog, _ ecu: Int) throws -> String? { try c.core.query("select part from psa_part where ecu=? order by part desc limit 1", [.int(ecu)]) { $0.text(0) }.first }

    public static func fill(_ s: SimECU, ident id: Catalog.PSAIdent, part: String) {
        var d = [UInt8](repeating: 0x20, count: max(id.pos.upperBound, 24))
        let b = ResponseParser.bytes(Substring(part)) ?? []
        for (i, x) in b.prefix(id.pos.count).enumerated() { d[id.pos.lowerBound + i] = x }
        s.data[id.ident] = d
    }

    /// ბლოკის საკუთარი სიიდან შემთხვევითი შეცდომები
    public static func codes(_ c: Catalog, _ ecu: Int, _ n: Int, _ r: inout SeededRNG) throws -> [SimDTC] {
        let l = try c.core.query("select code,raw from psa_dtc where ecu=? order by raw", [.int(ecu)]) { ($0.str(0), $0.str(1)) }
        return l.filter { $0.0 != "P0000" }.shuffled(using: &r).prefix(n).map { x in SimDTC(String(x.0.prefix(5)), ftb: x.1.count == 6 ? UInt8(x.1.suffix(2), radix: 16)! : 0, status: x.1.count == 6 ? 0x09 : 0x61) }
    }
}
