import Foundation

/// VW TP 2.0-ის გახსნილი არხი: საიდან ვიღებთ, სად ვგზავნით და პაკეტების რიგითი ნომრები
struct TPChannel: Sendable { var rx: UInt32; var tx: UInt32; var sent: UInt8 = 0; var got: UInt8 = 0 }

/// TP 2.0: VW-ის ჯგუფის 2003–2013 წლების ბევრი ბლოკი (ABS, ბალიშები, კლიმატი…) ჩვეულებრივ CAN მოთხოვნას არ პასუხობს.
/// ჯერ 200 მისამართზე იხსნება არხი, შემდეგ KWP2000 მოთხოვნა პაკეტებად მიდის და ბლოკის პაკეტს დასტური (ACK) სჭირდება.
/// კადრების ფორმატი შემოწმებულია ნამდვილი Audi A4 B8-ის ჩანაწერით (Caruspex, issue #93).
extension ELMSession {
    static let tpTiming = "0F8AFF32FF"

    func openVPW(_ a: ECUAddress) async throws {
        guard home == .j1850vpw, info.headers else { throw ELMFault.unknownCommand }
        let h = String(format: "6C%02XF1", Int(a.req & 0xFF))
        if h != header { guard try await at("ATSH" + h, key: "ATSH") else { throw ELMFault.unknownCommand }; header = h }
        if st != "64" { try await at("ATST64", key: "ATST"); st = "64" }
        openUnit = a
    }

    /// „ნედლი“ CAN: კადრები ისე მიდის, როგორც ვწერთ, სიგრძე ცვლადია (პროტოკოლი B, 11 ბიტი, 500 კბიტ/წმ)
    private func enterRaw() async throws {
        if raw20 { return }
        guard home == .can11_500, info.headers, info.supports("ATPB") else { throw ELMFault.unknownCommand }
        touched = true; raw20 = true
        guard try await at("ATPBC001", key: "ATPB"), try await at("ATSPB", key: "ATSPB"), try await at("ATCAF0", key: "ATCAF") else { throw ELMFault.unknownCommand }
        // TP 2.0-ის ბოლო პაკეტი (1x) ISO-TP-ის პირველ კადრს ჰგავს და ადაპტერმა მასზე თავისით არ უნდა გასცეს პასუხი (30 00 00)
        try await at("ATCFC0", key: "ATCFC")
        proto = .userB; resetTarget()
    }
    func leaveRaw() async throws {
        try await at("ATCAF1", key: "ATCAF")
        try await at("ATCFC1", key: "ATCFC")
        try await at("ATSP\(String(home.rawValue, radix: 16, uppercase: true))", key: "ATSP")
        proto = home; resetTarget(); st = ""; touched = false; raw20 = false; tp = nil
    }

    private func aim(_ tx: UInt32, _ rx: UInt32) async throws {
        let h = String(format: "%03X", Int(tx)), f = String(format: "%03X", Int(rx))
        if h != header { guard try await at("ATSH" + h, key: "ATSH") else { throw ELMFault.unknownCommand }; header = h }
        if f != filter {
            if !(try await at("ATCRA" + f, key: "ATCRA")) { try await at("ATCF" + f, key: "ATCF"); try await at("ATCM7FF", key: "ATCM") }
            filter = f
        }
    }
    /// ერთი კადრის გაგზავნა; აბრუნებს მხოლოდ `rx` მისამართის კადრებს
    private func frames(_ hex: String, _ rx: UInt32) async throws -> [[UInt8]] {
        let t = try await channel.send(hex, timeout: 3).text
        if t.uppercased().contains("ELM327") { try await recoverReset(); throw ELMFault.adapterError("RESET") }
        let r = ResponseParser.parse(t, proto: .userB)
        let f = r.frames.filter { $0.id == rx }.map(\.data)
        if f.isEmpty, let x = r.fault, x != .noData { throw x }
        return f
    }

    func openTP(_ a: ECUAddress) async throws {
        guard a.req <= 0xFF else { throw ELMFault.busInit }
        try await closeUnit()
        if touched, !raw20 { try await leaveLine() }
        try await enterRaw()
        // პასუხი მოკლედ უნდა დაველოდოთ: დასტური ბლოკს დაახლოებით 100 მწმ-ში ელოდება
        if st != "10" { try await at("ATST10", key: "ATST"); st = "10" }
        let u = UInt8(a.req)
        try await aim(0x200, 0x200 + a.req)
        var ids: (UInt32, UInt32)?
        for _ in 0..<2 where ids == nil {
            for f in try await frames(String(format: "%02XC00010000301", Int(u)), 0x200 + a.req) where f.count >= 7 {
                // D0 — არხი გახსნილია; D6–D8 — უარი. ზედა ბიტი „მისამართი არასწორია“
                guard f[1] == 0xD0, f[3] & 0x10 == 0, f[5] & 0x10 == 0 else { throw ELMFault.busInit }
                ids = (UInt32(f[2]) | UInt32(f[3] & 0x07) << 8, UInt32(f[4]) | UInt32(f[5] & 0x07) << 8)
            }
        }
        guard let (rx, tx) = ids else { throw ELMFault.busInit }
        tp = TPChannel(rx: rx, tx: tx)
        try await aim(tx, rx)
        let p = try await frames("A0" + Self.tpTiming, rx)
        guard p.contains(where: { $0.first == 0xA1 }) else { tp = nil; throw ELMFault.busInit }
        openUnit = a
    }
    func closeTP() async throws {
        guard let c = tp else { return }
        tp = nil
        do { try await aim(c.tx, c.rx); _ = try await channel.send("A8", timeout: 2) } catch ELMFault.linkClosed { throw ELMFault.linkClosed } catch {}
    }

    /// მოთხოვნა ერთ პაკეტში და სრული პასუხი. „დამელოდე“ (7F xx 78) აქვე იკითხება, რადგან საბოლოო პასუხი თავისით მოდის.
    func transferTP(_ q: [UInt8]) async throws -> [UInt8] {
        guard var c = tp else { throw ELMFault.busInit }
        defer { if tp != nil { tp = c } }
        var f = try await frames(Self.hex([0x10 | c.sent & 15, 0, UInt8(q.count)] + q), c.rx)
        c.sent &+= 1
        var data: [UInt8] = [], total: Int?, idle = 0, patience = 12, done: [UInt8]?
        for _ in 0..<200 {
            var ack = false, test = false, heard = false
            for x in f {
                guard let op = x.first else { continue }
                switch op >> 4 {
                case 0x0...0x3:
                    heard = true
                    let wants = op >> 4 < 2          // 0x და 1x პაკეტს დასტური სჭირდება
                    guard op & 15 == c.got & 15 else {
                        // იგივე პაკეტი ხელახლა მოვიდა: ჩვენი დასტური დაიგვიანა. სხვა ნომერი — კადრი დაიკარგა
                        if (c.got &- op) & 15 <= 8 { ack = ack || wants; continue }
                        throw ELMFault.malformed("TP2.0")
                    }
                    c.got &+= 1
                    if total == nil {
                        guard x.count >= 3 else { throw ELMFault.malformed("TP2.0") }
                        total = Int(x[1] & 0x7F) << 8 | Int(x[2]); data = Array(x.dropFirst(3))
                    } else { data += x.dropFirst() }
                    ack = ack || wants
                    if op & 0x10 != 0, let n = total {      // 1x და 3x — ბოლო პაკეტი
                        guard data.count >= n else { throw ELMFault.malformed("TP2.0") }
                        let m = Array(data.prefix(n))
                        total = nil; data = []
                        if m.count >= 3, m[0] == 0x7F, m[2] == 0x78 { idle = 0; patience = 40 } else { done = m }
                    }
                case 0xA:
                    if op == 0xA3 { test = true; heard = true } else if op == 0xA8 || op == 0xA4 { throw ELMFault.busInit }
                case 0x9: heard = true               // ბლოკი დროებით მზად არ არის
                default: break
                }
            }
            if ack {
                f = try await frames(String(format: "B%X", Int(c.got & 15)), c.rx)
                if done == nil { idle = 0; continue }
            }
            if let m = done { return m }
            idle = heard ? 0 : idle + 1
            guard idle < patience else { throw ELMFault.noData }
            f = try await frames(test ? "A1" + Self.tpTiming : "A3", c.rx)
        }
        throw ELMFault.noData
    }

    // MARK: ქსელის ძებნა

    public enum Knock: Sendable, Equatable { case silent, found(UInt32), noisy }

    /// „აქ ხარ?“ (3E 00) ერთ მისამართზე, ნაკადის მართვისა და ზუსტი ფილტრის გარეშე: ორი ბრძანება რვის ნაცვლად.
    /// wide — პასუხი 400–7FF-დან მიიღება (Chrysler, PSA), თორემ მხოლოდ 700–7FF-დან. ext — BMW-ს ბლოკის ნომერი 6F1-ზე.
    public func knock(_ q: UInt32, ext: UInt8? = nil, wide: Bool = false) async throws -> Knock { try await exclusive { try await self.knockNow(q, ext, wide) } }
    private func knockNow(_ q: UInt32, _ ext: UInt8?, _ wide: Bool) async throws -> Knock {
        guard home.isCAN, info.headers else { throw ELMFault.unknownCommand }
        try await leaveLine()
        let is29 = q > 0x7FF
        if is29 != proto.is29bit {
            let p: OBDProtocol = is29 ? (proto == .can11_250 ? .can29_250 : .can29_500) : (proto == .can29_250 ? .can11_250 : .can11_500)
            try await at("ATSP\(p.rawValue)", key: "ATSP"); proto = p; resetTarget()
        }
        let e = ext.map { String(format: "%02X", Int($0)) } ?? ""
        if e != cea { let ok = try await at("ATCEA" + e, key: "ATCEA"); if !ok && !e.isEmpty { throw ELMFault.unknownCommand }; cea = e }
        if is29 { let pr = String(format: "%02X", Int(q >> 24)); if pr != priority { try await at("ATCP" + pr, key: "ATCP"); priority = pr } }
        let h = is29 ? String(format: "%06X", Int(q & 0xFFFFFF)) : String(format: "%03X", Int(q))
        if h != header { guard try await at("ATSH" + h, key: "ATSH") else { throw ELMFault.unknownCommand }; header = h }
        let f: (String, String) = is29 ? ("18DAF100", "1FFFFF00") : ext != nil ? ("600", "700") : wide ? ("400", "400") : ("700", "700")
        if "?" + f.0 != filter {
            if try await at("ATCF" + f.0, key: "ATCF") { try await at("ATCM" + f.1, key: "ATCM") } else if !(try await at("ATCRA", key: "ATCRA")) { try await at("ATAR", key: "ATAR") }
            filter = "?" + f.0
        }
        if st != "10" { try await at("ATST10", key: "ATST"); st = "10" }
        let t: String
        do { t = try await channel.send("3E00", timeout: 1.5).text } catch ELMFault.timeout { return .noisy }
        if t.uppercased().contains("ELM327") { try await recoverReset(); return .silent }
        let r = ResponseParser.parse(t, proto: proto)
        let skip = ext == nil ? 0 : 1
        var hit = Set<UInt32>(), other = 0
        for x in r.frames where x.id != q {
            let d = Array(x.data.dropFirst(skip))
            // 02 7E 00 — დადებითი, 03 7F 3E xx — უარყოფითი: ორივე ნიშნავს, რომ ბლოკი არსებობს
            if d.count >= 3, d[0] == 2 && d[1] == 0x7E || d[0] == 1 && d[1] == 0x7E || d[0] == 3 && d[1] == 0x7F && d[2] == 0x3E { hit.insert(x.id) } else { other += 1 }
        }
        // რამდენიმე ბლოკმა ერთად უპასუხა: ეს საერთო მისამართია და არა ბლოკი
        if hit.count == 1 { return .found(hit.first!) }
        return hit.isEmpty && (other > 2 || r.fault == .bufferFull) ? .noisy : .silent
    }
}
