import Foundation

public struct ECUMessage: Sendable, Equatable {
    /// CAN: სრული იდენტიფიკატორი; K‑Line/J1850: გამომგზავნის ბაიტი
    public let source: UInt32
    public let payload: [UInt8]
    /// false — კადრი აკლია, მიმდევრობა დარღვეულია ან საკონტროლო ჯამი არ ემთხვევა
    public let complete: Bool
    public init(source: UInt32, payload: [UInt8], complete: Bool = true) { self.source = source; self.payload = payload; self.complete = complete }
}

public struct ParsedReply: Sendable, Equatable {
    public var messages: [ECUMessage] = []
    public var fault: ELMFault?
    /// CAN კადრები დაუმუშავებლად (GMLAN UUDT-სთვის)
    public var frames: [(id: UInt32, data: [UInt8])] = []
    public static func == (a: ParsedReply, b: ParsedReply) -> Bool {
        a.messages == b.messages && a.fault == b.fault && a.frames.map(\.id) == b.frames.map(\.id) && a.frames.map(\.data) == b.frames.map(\.data)
    }
}

public enum ResponseParser {
    static let hexSet = Set("0123456789ABCDEFabcdef")

    public static func faultToken(_ line: String) -> ELMFault? {
        let u = line.uppercased()
        if u == "?" { return .unknownCommand }
        if u.contains("NO DATA") || u.contains("NODATA") { return .noData }
        if u.contains("UNABLE TO CONNECT") || u.contains("UNABLETOCONNECT") { return .unableToConnect }
        if u.contains("CAN ERROR") { return .canError }
        if u.contains("BUS INIT") && u.contains("ERROR") { return .busInit }
        if u.contains("BUS ERROR") { return .busError }
        if u.contains("BUS BUSY") { return .busBusy }
        if u.contains("BUFFER FULL") { return .bufferFull }
        if u.contains("STOPPED") { return .stopped }
        if u.contains("DATA ERROR") { return .dataError }
        if u.contains("RX ERROR") { return .rxError }
        if u.contains("FB ERROR") { return .feedback }
        if u.contains("LV RESET") || u.contains("LP ALERT") { return .lowVoltage }
        if u.contains("ACT ALERT") { return .actAlert }
        if u.hasPrefix("ERR") { return .adapterError(String(u.prefix(6))) }
        return nil
    }

    /// - headers: ATH1 ჩართულია; ext: პასუხის პირველი ბაიტი გაფართოებული მისამართია (BMW და სხვ.)
    public static func parse(_ text: String, proto: OBDProtocol, headers: Bool = true, ext: Bool = false) -> ParsedReply {
        var r = ParsedReply()
        var lines: [String] = []
        for var l in text.split(whereSeparator: { $0 == "\r" || $0 == "\n" }).map(String.init) {
            for noise in ["SEARCHING...", "SEARCHING", "BUS INIT: ...OK", "BUS INIT: OK", "BUS INIT: ", "...OK"] where l.uppercased().contains(noise) && !l.uppercased().contains("ERROR") {
                l = l.replacingOccurrences(of: noise, with: "", options: .caseInsensitive)
            }
            l = l.trimmingCharacters(in: CharacterSet(charactersIn: " .\t"))
            if l.isEmpty { continue }
            // მონაცემი + „<RX ERROR“ / „<DATA ERROR“ ერთსა და იმავე სტრიქონზე
            if let m = l.firstIndex(of: "<") {
                if let f = faultToken(String(l[m...])) { r.fault = r.fault ?? f }
                continue
            }
            if let f = faultToken(l) {
                if f != .noData || r.fault == nil { r.fault = f }
                continue
            }
            lines.append(l)
        }
        let isCAN = proto.isCAN || (proto == .auto && headers && lines.contains { compact($0).count % 2 == 1 || compact($0).uppercased().hasPrefix("18D") })
        if !headers { r.messages = parseNoHeaders(lines, can: proto.isCAN || proto == .auto); }
        else if isCAN { parseCAN(lines, proto: proto, ext: ext, into: &r) }
        else { r.messages = lines.compactMap { parseLegacy($0, proto: proto) } }
        if r.messages.isEmpty, r.frames.isEmpty, r.fault == nil { r.fault = lines.isEmpty ? .noData : .malformed(lines.first ?? "") }
        if !r.messages.isEmpty, r.fault == .noData { r.fault = nil }
        return r
    }

    static func compact(_ s: String) -> String { s.filter { $0 != " " } }

    static func bytes(_ s: Substring) -> [UInt8]? {
        guard s.count % 2 == 0 else { return nil }
        var out: [UInt8] = []; out.reserveCapacity(s.count / 2)
        var i = s.startIndex
        while i < s.endIndex {
            let j = s.index(i, offsetBy: 2)
            guard let b = UInt8(s[i..<j], radix: 16) else { return nil }
            out.append(b); i = j
        }
        return out
    }

    private struct Assembly { var total = 0; var data: [UInt8] = []; var next: UInt8 = 1; var bad = false }

    private static func parseCAN(_ lines: [String], proto: OBDProtocol, ext: Bool, into r: inout ParsedReply) {
        var open: [UInt32: Assembly] = [:]
        var order: [(UInt32, Assembly)] = []
        func finish(_ id: UInt32, _ a: Assembly) { order.append((id, a)) }
        for l in lines {
            let c = compact(l)
            guard c.allSatisfy({ hexSet.contains($0) }) else { r.fault = r.fault ?? .malformed(l); continue }
            // 11-ბიტიანი იდენტიფიკატორი 3 ნიშანია, 29-ბიტიანი — 8. არასწორი სიგრძე ნიშნავს დაკარგულ სიმბოლოს
            let idLen: Int
            switch proto {
            case .can29_500, .can29_250: idLen = 8
            case .can11_500, .can11_250: idLen = 3
            default: idLen = c.count % 2 == 1 ? 3 : 8
            }
            guard c.count % 2 == idLen % 2 else { r.fault = r.fault ?? .malformed(l); continue }
            guard c.count > idLen, let id = UInt32(c.prefix(idLen), radix: 16), let data0 = bytes(c.dropFirst(idLen)), !data0.isEmpty,
                  data0.count <= 8 || (data0[0] >> 4 == 0 && Int(data0[0]) == data0.count - 1) else {
                r.fault = r.fault ?? .malformed(l); continue
            }
            r.frames.append((id, data0))
            let data = ext ? Array(data0.dropFirst()) : data0
            let full = ext ? 7 : 8
            guard let pci = data.first else { continue }
            switch pci >> 4 {
            case 0:
                let n = Int(pci & 0x0F)
                guard n > 0, n <= 7 || n == data.count - 1 else { continue }
                let body = Array(data.dropFirst().prefix(n))
                order.append((id, Assembly(total: n, data: body, next: 0, bad: body.count < n)))
            case 1:
                guard data.count >= 2 else { r.fault = r.fault ?? .malformed(l); continue }
                if let old = open[id] { var o = old; o.bad = true; finish(id, o) }
                // პირველი და შუალედური კადრები ყოველთვის სავსეა; მოკლე კადრი = დაკარგული ბაიტი
                open[id] = Assembly(total: Int(pci & 0x0F) << 8 | Int(data[1]), data: Array(data.dropFirst(2)), bad: data.count != full)
            case 2:
                guard var a = open[id] else { r.fault = r.fault ?? .malformed(l); continue }
                let seq = pci & 0x0F
                if seq != a.next & 0x0F {
                    if seq == (a.next &- 1) & 0x0F { continue }      // გამეორებული კადრი
                    a.bad = true
                }
                a.next = seq &+ 1
                if data.count != full, a.total - a.data.count > data.count - 1 { a.bad = true }
                a.data += data.dropFirst()
                if a.data.count >= a.total { a.data = Array(a.data.prefix(a.total)); open[id] = nil; finish(id, a) } else { open[id] = a }
            default: continue                                          // FC და უცნობი კადრი
            }
        }
        for (id, a) in open.sorted(by: { $0.key < $1.key }) { var b = a; b.bad = true; finish(id, b) }
        r.messages = order.map { ECUMessage(source: $0.0, payload: $0.1.data, complete: !$0.1.bad) }
        if r.messages.contains(where: { !$0.complete }), r.fault == nil { r.fault = .malformed("ISO-TP") }
    }

    /// J1850 / ISO 9141 / KWP2000: 3 ბაიტი სათაური, მონაცემი, საკონტროლო ჯამი
    static func parseLegacy(_ line: String, proto: OBDProtocol) -> ECUMessage? {
        let c = compact(line)
        guard c.allSatisfy({ hexSet.contains($0) }), let b = bytes(Substring(c)), b.count >= 5 else { return nil }
        let src = UInt32(b[2])
        var body = Array(b[3..<(b.count - 1)])
        var ok = true
        let ck = b[b.count - 1]
        if proto.isKWP || (proto == .auto && b[0] & 0x80 != 0 && b[0] & 0x3F != 0) {
            var n = Int(b[0] & 0x3F)
            if n == 0, let f = body.first { n = Int(f); body.removeFirst() }
            if body.count < n { ok = false } else { body = Array(body.prefix(n)) }
            ok = ok && sum(b.dropLast()) == ck
        } else if proto == .j1850pwm || proto == .j1850vpw {
            ok = crc8(b.dropLast()) == ck
        } else {
            ok = sum(b.dropLast()) == ck
        }
        return ECUMessage(source: src, payload: body, complete: ok)
    }

    static func sum(_ b: ArraySlice<UInt8>) -> UInt8 { b.reduce(0, &+) }
    public static func crc8(_ b: ArraySlice<UInt8>) -> UInt8 {
        var crc: UInt8 = 0xFF
        for x in b { crc ^= x; for _ in 0..<8 { crc = crc & 0x80 != 0 ? (crc << 1) ^ 0x1D : crc << 1 } }
        return ~crc
    }

    /// კლონები, რომლებსაც ATH1 არ აქვთ: „014“, „0:4902…“, „1:…“
    static func parseNoHeaders(_ lines: [String], can: Bool) -> [ECUMessage] {
        var out: [ECUMessage] = []
        var total = 0
        var data: [UInt8] = []
        var next = 0
        var bad = false
        func flush() {
            if total > 0 { out.append(ECUMessage(source: 0, payload: Array(data.prefix(total)), complete: !bad && data.count >= total)) }
            total = 0; data = []; next = 0; bad = false
        }
        for l in lines {
            let c = compact(l)
            if let k = c.firstIndex(of: ":"), let n = Int(c[..<k], radix: 16) {
                guard let b = bytes(c[c.index(after: k)...]) else { bad = true; continue }
                if n != next & 0xF { bad = true }
                next = n + 1
                data += b
                if total > 0, data.count >= total { flush() }
            } else if c.count == 3, let n = Int(c, radix: 16), can {
                flush(); total = n
            } else if let b = bytes(Substring(c)) {
                flush()
                out.append(ECUMessage(source: 0, payload: b))
            }
        }
        flush()
        return out
    }
}
